# frozen_string_literal: true

module User::Authentication
  extend ActiveSupport::Concern

  BLOCKED_EMAIL_TLDS = %w[.ru .su].freeze

  included do
    has_many :sessions, dependent: :delete_all
    has_many :magic_links, dependent: :delete_all
    validates :email, presence: true, uniqueness: { case_sensitive: false }, format: { with: URI::MailTo::EMAIL_REGEXP }
    # Only a new or changing address: the upstream list grows monthly, and an
    # account whose domain joins it must still sign in and still be bannable.
    # A domain an organization proved it owns over DNS is no throwaway,
    # whatever the list says.
    validates :email, nondisposable: true, if: :will_save_change_to_email?, unless: :verified_sso_domain_email?
    validate :reject_blocked_email_tlds

    normalizes :email, with: ->(value) { value.strip.downcase.presence }
  end

  def send_magic_link(**attributes)
    attributes[:purpose] = attributes.delete(:for) if attributes.key?(:for)

    magic_link = with_lock do
      magic_links.where(purpose: MagicLink.purposes_sharing_slot_with(attributes[:purpose])).delete_all
      magic_links.create!(attributes)
    end

    deliver_magic_link(magic_link)
    magic_link
  end

  # Takes the same lock as code issuance, so a replacement and a confirmation
  # cannot race, and spends the code in the same transaction as the change: if
  # the change fails, the code is still usable. Returns the previous address, or
  # false when the code does not match.
  def confirm_email_change!(code, new_email:, keeping:)
    with_lock do
      magic_link = magic_links.consume(code, purpose: :email_change, new_email: new_email)
      next false unless magic_link

      previous_email = email
      update!(email: magic_link.new_email, email_verified_at: Time.current)
      sessions.where.not(id: keeping).destroy_all
      AuditLog.log_for_memberships!(memberships, action: "user.email_changed", metadata: { changes: { email: [previous_email, email] } })
      previous_email
    end
  end

  def can_authenticate?
    !banned? && !redacted?
  end

  def can_authenticate_with_magic_link?
    can_authenticate? && SsoConnection.enforced_for_email(email).nil?
  end

  def email_verified?
    email_verified_at.present?
  end

  # True the first time only.
  def verify_email!
    with_lock { update!(email_verified_at: Time.current) unless email_verified? }
  end

  private

  def verified_sso_domain_email?
    SsoDomain.verified.exists?(domain: SsoConnection.domain_for(email))
  end

  def deliver_magic_link(magic_link)
    # The reader just asked for this code, so the request's language is theirs.
    mailer = MagicLinkMailer.with(recipient: self, requested_in: I18n.locale)

    case magic_link.purpose
    when "email_change" then mailer.email_change_verification(magic_link).deliver_later
    when "sudo" then mailer.sudo_code(magic_link).deliver_later
    else mailer.sign_in_instructions(magic_link).deliver_later
    end
  end

  def reject_blocked_email_tlds
    return if email.blank?

    domain = email.split("@", 2).last
    return if domain.blank?

    errors.add(:email, :blocked_email) if BLOCKED_EMAIL_TLDS.any? { |tld| domain.downcase.end_with?(tld) }
  end
end
