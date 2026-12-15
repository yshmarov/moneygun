# frozen_string_literal: true

class User < ApplicationRecord
  class PlatformAdminGranted < StandardError; end

  include AgreementSubject
  include User::Authentication
  include User::Banning
  include User::MarketingConsent
  include User::Multitenancy
  include User::Onboarding
  include User::Redaction
  include User::TwoFactor

  MAX_AVATAR_SIZE = 3.megabytes.freeze

  has_referrals
  has_many :notifications, as: :recipient, class_name: "Noticed::Notification", dependent: :destroy
  has_many :access_tokens, class_name: "User::AccessToken", dependent: :delete_all
  # The database cascades to the connection's grants, tokens and organizations.
  has_many :oauth_connections, class_name: "Oauth::Connection", dependent: :delete_all

  has_one_attached :avatar do |attachable|
    attachable.variant :thumb, resize_to_fit: [256, 256], saver: { keep: :none, quality: 80 }, format: :webp
  end

  strips_file_metadata :avatar
  scans_for_viruses :avatar

  before_destroy :ensure_no_audit_footprint, prepend: true
  after_save { @preprocess_avatar = attachment_changes["avatar"].present? }
  after_commit :preprocess_avatar, on: %i[create update]
  after_update_commit :log_name_changed, if: :saved_change_to_name?
  after_update_commit :log_admin_changed, if: :saved_change_to_admin?

  validates :name, length: { maximum: 100 }, allow_blank: true
  validates :avatar, content_type: IMAGE_CONTENT_TYPES
  validates :avatar, size: { less_than: MAX_AVATAR_SIZE, message: "must be less than #{MAX_AVATAR_SIZE / 1.megabyte}MB" }

  def self.ransackable_attributes(_auth_object = nil)
    %w[id email]
  end

  def self.ransackable_associations(_auth_object = nil)
    []
  end

  def mail_locale(requested_in: nil)
    MailLocale.resolve(saved: locale, requested_in: requested_in)
  end

  def unseen_notifications_count
    @unseen_notifications_count ||= notifications.unseen.count
  end

  def name
    self[:name].presence || (redacted? ? I18n.t("users.closed_account_name") : email.split("@").first)
  end

  def display_email
    email unless redacted?
  end

  def avatar_thumbnail
    avatar.variable? ? avatar.variant(:thumb) : avatar
  end

  def active_storage_publicly_accessible?
    true
  end

  def admin_access?
    admin? && !banned? && two_factor_enabled?
  end

  def audit_footprint?
    AuditLog.exists?(actor: memberships)
  end

  # A deleted organization waiting out its retention still names its owner, so
  # the account stays (redacted) until the purge destroys the organization.
  def retained_footprint?
    owned_organizations.exists? || audit_footprint? || memberships.joins(:project_management_projects).exists?
  end

  def undeletable_reasons
    reasons = []
    reasons << :owns_organizations if owned_organizations.kept.exists?

    organizations_blocking_closure.each do |reason, names|
      reasons << [reason, { organizations: names.sort.to_sentence }]
    end

    reasons
  end

  private

  def organizations_blocking_closure
    memberships.active.in_kept_organizations.includes(:organization).each_with_object({}) do |membership, grouped|
      (membership.undeactivatable_reasons - [:owner]).each do |reason|
        (grouped[reason] ||= []) << membership.organization.name
      end
    end
  end

  def preprocess_avatar
    ActiveStorage::PreprocessVariantsJob.perform_later(self, "avatar") if @preprocess_avatar && avatar.attached?
  ensure
    @preprocess_avatar = false
  end

  def ensure_no_audit_footprint
    return unless audit_footprint?

    errors.add(:base, :has_audit_footprint)
    throw(:abort)
  end

  def log_name_changed
    AuditLog.log_for_memberships!(
      memberships,
      action: "user.name_changed",
      actor_kind: Current.scim_connection ? "scim" : Current.actor_kind.presence || "member",
      metadata: { changes: { name: saved_change_to_name }, scim_connection_id: Current.scim_connection&.id }.compact
    )
  end

  def log_admin_changed
    AuditLog.log!(
      organization: nil,
      subject: self,
      actor: Current.user,
      actor_kind: Current.user ? "admin" : "system",
      action: "user.admin_changed",
      metadata: { changes: { admin: saved_change_to_admin } }
    )
    return unless admin?

    Appsignal.send_error(PlatformAdminGranted.new("Platform admin access granted")) do
      Appsignal.add_tags(user_id: id, granted_by_user_id: Current.user&.id)
    end
  end
end
