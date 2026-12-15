# frozen_string_literal: true

# One consent: a person lets one assistant app act for them in the organizations
# they ticked. It works like a personal token, with the person's live role, but
# only in those organizations, and it ends 90 days after consent.
class Oauth::Connection < ApplicationRecord
  include ApiActivity

  LIFETIME = 90.days
  # Accepting an invitation joins an organization the person never ticked.
  SCOPES = (User::AccessToken::SCOPES - %w[invitations:respond]).freeze

  belongs_to :user
  belongs_to :application, class_name: "Oauth::Application"
  has_many :connection_organizations, class_name: "Oauth::ConnectionOrganization", dependent: :delete_all
  has_many :organizations, through: :connection_organizations
  has_many :access_grants, class_name: "Oauth::AccessGrant", dependent: :delete_all
  has_many :access_tokens, class_name: "Oauth::AccessToken", dependent: :delete_all

  validates :authorized_at, :expires_at, presence: true
  validate :valid_scopes, on: :create
  validate :reachable_organizations, on: :create
  validate :permitted_user, on: :create
  attr_readonly :user_id, :application_id, :scopes, :authorized_at, :expires_at

  after_create_commit -> { Oauth::ConnectionMailer.with(recipient: user, connection: self).created.deliver_later }

  scope :active, -> { where(revoked_at: nil).where("oauth_connections.expires_at > ?", Time.current) }
  scope :reaching, ->(organization) { joins(:connection_organizations).where(oauth_connection_organizations: { organization_id: organization.id }) }

  # A new consent replaces the person's earlier connection to the same app, so
  # asking for more scopes never leaves the narrower connection alive beside it.
  # The lock makes two consents at once take turns, so the second sees the first.
  def self.authorize!(user:, application:, scopes:, organizations:)
    transaction do
      User.where(id: user.id).lock.pick(:id)
      # Wait for a policy change without making consents from different people wait for each other.
      organizations = Organization.order(:id).lock("FOR SHARE").find(organizations.map(&:id).uniq)
      active.where(user:, application:).find_each(&:revoke!)
      now = Time.current
      connection = new(user:, application:, scopes:, authorized_at: now, expires_at: now + LIFETIME)
      connection.connection_organizations.build(organizations.map { { organization: it } })
      connection.save!
      connection.audit!("integration.connection_created", organizations, scopes: connection.scopes)
      connection
    end
  end

  # The connection behind a bearer token issued for exactly this resource (RFC 8707).
  def self.authenticate(bearer, resource: Mcp.resource)
    token = Oauth::AccessToken.by_token(bearer.to_s)
    token.connection if token&.accessible? && token.resource.to_s.split == [resource]
  end

  def refusal_code
    return "revoked" if revoked_at?
    return "expired" unless expires_at.future?

    "unavailable" unless Mcp.permitted_for?(user)
  end

  def usable?
    refusal_code.nil?
  end

  def credential_type = "connection"

  # The audit actor kind of a request made through this connection.
  def actor_kind = "mcp"

  def reference
    "#{credential_type}:#{id}"
  end

  def audit_reference
    { token_id: to_param, token_type: credential_type, client: application.name, client_address: application.redirect_hosts }
  end

  # Calls run with the consented scopes whatever a token says, so a refresh
  # that asks for fewer would be promised a narrowing nobody enforces.
  def consented?(scope)
    scope.to_s.split.sort == scopes.sort
  end

  def permits?(membership)
    usable? && membership.user_id == user_id && reaches?(membership.organization)
  end

  def reaches?(organization)
    Mcp.enabled?(organization) && connection_organizations.exists?(organization_id: organization.id)
  end

  # A newcomer's connection holds no organization until it creates the first.
  # One whose organizations are all out of reach is not waiting for anything.
  def awaiting_first_organization?
    connection_organizations.none?
  end

  # An organization the connection itself created joins it: the person asked for
  # it through this app, so it is not a silent addition.
  def add_organization!(organization)
    connection_organizations.find_or_create_by!(organization:)
  end

  def revoke!
    return if revoked_at?

    transaction do
      update!(revoked_at: Time.current)
      revoke_tokens
      audit!("integration.connection_revoked", Organization.where(id: connection_organizations.select(:organization_id)))
    end
  end

  # An administrator cuts off their own organization without touching the
  # person's other organizations. The last one out ends the connection.
  def revoke_for!(organization)
    transaction do
      next if connection_organizations.where(organization:).delete_all.zero?

      audit!("integration.connection_organization_removed", [organization])
      revoke! unless connection_organizations.exists?
    end
  end

  # Each organization's trail gets its own row. The actor is the administrator
  # acting in that organization, or the person themself; with neither signed in
  # (a replayed refresh token, a job) it is the system.
  def audit!(action, organizations, **metadata)
    own = Current.user == user ? user.memberships.where(organization: organizations).index_by(&:organization_id) : {}
    organizations.each do |organization|
      actor = Current.membership&.organization_id == organization.id ? Current.membership : own[organization.id]
      AuditLog.log!(organization:, actor:, action:, mini_app: "organization", actor_kind: actor ? "member" : "system",
                    metadata: audit_reference.merge(metadata))
    end
  end

  private

  def revoke_tokens
    now = Time.current
    access_tokens.where(revoked_at: nil).update_all(revoked_at: now) # rubocop:disable Rails/SkipsModelValidations
    access_grants.where(revoked_at: nil).update_all(revoked_at: now) # rubocop:disable Rails/SkipsModelValidations
  end

  def valid_scopes
    errors.add(:scopes, :invalid) unless scopes.present? && (scopes - SCOPES).empty?
  end

  # Not for someone whose sign-in is enforced through an identity provider, and not for a banned or erased account.
  def permitted_user
    errors.add(:user, :invalid) unless Mcp.permitted_for?(user)
  end

  # A connection that reaches nothing must be able to create its first organization.
  def reachable_organizations
    chosen = connection_organizations.map(&:organization)
    reachable = if chosen.empty?
                  scopes.to_a.include?("organizations:create")
                else
                  user.memberships.active.where(organization: chosen).count == chosen.size && chosen.all? { Mcp.enabled?(it) }
                end
    errors.add(:organizations, :invalid) unless reachable
  end
end
