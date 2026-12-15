# frozen_string_literal: true

class Organization < ApplicationRecord
  ICON = "svg/briefcase.svg"
  AUDITED_FIELDS = %w[name privacy_setting website admin_granted_access require_two_factor assistants_allowed].freeze

  # Before Multitenancy: a membership refuses to go while it still has projects.
  include Organization::ProjectManagement

  has_many :data_exports, dependent: :destroy
  has_many :access_tokens, class_name: "Organization::AccessToken", dependent: :delete_all
  has_many :webhook_endpoints, as: :owner, foreign_key: :organization_id, inverse_of: :owner, dependent: :destroy
  has_many :integration_events, as: :owner, foreign_key: :organization_id, inverse_of: :owner, dependent: :delete_all

  include Organization::Multitenancy
  include Organization::Transfer
  include Organization::Billing
  include Organization::Logo
  include Organization::Community
  include Organization::Onboarding
  include Organization::TwoFactorRequirement
  include AgreementSubject
  include Auditable

  strips_file_metadata :logo
  scans_for_viruses :logo

  validates :name, presence: true, length: { maximum: 100 }
  validates :website, format: { with: %r{\Ahttps?://.+\z}i }, allow_blank: true

  scope :kept, -> { where(deleted_at: nil) }
  scope :soft_deleted, -> { where.not(deleted_at: nil) }

  audit_changes(*AUDITED_FIELDS, action: "organization.updated", mini_app: "organization", organization: :itself)

  before_destroy :ensure_no_active_subscription, prepend: true

  def self.ransackable_attributes(_auth_object = nil)
    %w[id name]
  end

  def self.ransackable_associations(_auth_object = nil)
    []
  end

  def active_storage_publicly_accessible?
    true
  end

  def undeletable_reasons
    active_subscription? ? [:has_active_subscription] : []
  end

  def deleted?
    deleted_at.present?
  end

  # Turning assistants back on later must not revive connections made before:
  # each member consents again.
  def forbid_assistants!
    with_lock("FOR NO KEY UPDATE") do
      update!(assistants_allowed: false)
      Oauth::Connection.active.reaching(self).includes(:user, :application).find_each { it.revoke_for!(self) }
    end
  end

  def erase!
    recipients = memberships.active.includes(:user).map(&:user) - [Current.user]
    return false if deleted? || active_subscription?

    transaction do
      invitations.destroy_all
      sso_connection&.destroy
      scim_connection&.destroy
      update!(deleted_at: Time.current)
      Oauth::Connection.active.reaching(self).find_each { it.revoke_for!(self) }
      AuditLog.log!(organization: self, actor: Current.membership, actor_kind: Current.audit_actor_kind,
                    action: "organization.soft_deleted", metadata: { organization_name: name })
    end

    Membership::OrganizationDeletedNotifier.with(organization_name: name).deliver(recipients) if recipients.any?
    true
  end

  private

  def ensure_no_active_subscription
    return unless active_subscription?

    errors.add(:base, :has_active_subscription)
    throw(:abort)
  end
end
