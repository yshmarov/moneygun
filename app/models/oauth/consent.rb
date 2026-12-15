# frozen_string_literal: true

# What the consent screen shows for one authorization request, and what
# approving or denying it sends back to the app.
class Oauth::Consent
  attr_reader :user, :pre_auth

  def initialize(user:, pre_auth:)
    @user = user
    @pre_auth = pre_auth
  end

  def application
    pre_auth.client.application
  end

  def scopes
    pre_auth.scopes.to_a
  end

  # The app's own claim: shown so the person can check it, never as a verified identity.
  def destination
    Oauth::Application.destination_of(pre_auth.redirect_uri)
  end

  # Nothing caps the role an invitation gives, so this scope can hand out administrator access.
  def invites_administrators?
    scopes.include?("members:write")
  end

  # The request as the consent form sends it back: nothing is kept server-side.
  def request_params
    {
      client_id: pre_auth.client.uid, redirect_uri: pre_auth.redirect_uri, response_type: pre_auth.response_type,
      scope: pre_auth.scope, state: pre_auth.state, code_challenge: pre_auth.code_challenge,
      code_challenge_method: pre_auth.code_challenge_method, resource: pre_auth.resource_indicators.first
    }.compact
  end

  def organizations
    @organizations ||= member_organizations.select { Mcp.enabled?(it) }.sort_by(&:name)
  end

  def available?
    permitted? && (organizations.any? || starts_empty?)
  end

  # Sign-in enforced through an organization's identity provider rules assistants out for this person.
  def permitted?
    Mcp.permitted_for?(user)
  end

  def blocked_by_organization?
    member_organizations.any? { Mcp.offered?(it) && !it.assistants_allowed? }
  end

  def blocked_by_single_sign_on?
    user.can_authenticate? && !permitted?
  end

  def preselected?(organization)
    organizations.one? || replaced_organization_ids.include?(organization.id)
  end

  # Someone with no organization connects so that the app creates their first
  # one. A member whose organizations are blocked is not such a person.
  def starts_empty?
    may_choose_none? && user.active_organizations.none?
  end

  # An app that creates organizations needs none of the existing ones.
  def may_choose_none?
    scopes.include?("organizations:create")
  end

  # Returns nil unless every ticked organization is one the screen offered.
  def approve(organization_params)
    ticked = Array(organization_params).map(&:to_s).compact_blank.uniq
    chosen = organizations.select { it.to_param.in?(ticked) }
    return unless permitted?
    return if chosen.size != ticked.size || (chosen.empty? && !may_choose_none?)

    Oauth::Connection.transaction do
      connection = Oauth::Connection.authorize!(user:, application:, scopes:, organizations: chosen)
      request.authorize.tap { it.issued_token.update!(connection:) }
    end
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.is_a?(Oauth::Connection) && e.record.errors.of_kind?(:organizations, :invalid)

    @member_organizations = nil
    @organizations = nil
  end

  delegate :deny, to: :request

  private

  def member_organizations
    @member_organizations ||= user.memberships.active.includes(:organization).map(&:organization)
  end

  def request
    Doorkeeper::OAuth::CodeRequest.new(pre_auth, user)
  end

  def replaced_organization_ids
    @replaced_organization_ids ||= Oauth::ConnectionOrganization
                                   .where(connection: Oauth::Connection.active.where(user:, application:))
                                   .pluck(:organization_id)
  end
end
