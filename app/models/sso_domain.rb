# frozen_string_literal: true

require "resolv"

class SsoDomain < ApplicationRecord
  TXT_PREFIX = "moneygun-verification"

  belongs_to :sso_connection
  has_secure_token :verification_token

  normalizes :domain, with: ->(value) { value.to_s.strip.downcase.delete_prefix("@").presence }

  validates :domain, presence: true, uniqueness: { scope: :sso_connection_id },
                     format: { with: /\A[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+\z/ }
  validate :verified_domain_is_not_claimed_elsewhere, if: :verified?
  validate :verifying_must_not_lock_out_current_session, if: -> { verified_at_changed? && verified? }

  scope :verified, -> { where.not(verified_at: nil) }
  scope :pending, -> { where(verified_at: nil) }
  scope :ordered, -> { order(:domain) }

  def verified? = verified_at.present?
  def txt_record = "#{TXT_PREFIX}=#{verification_token}"

  #
  # Returns whether the domain came out verified. When it did not, no errors
  # means the TXT record is not published yet; a :taken error means another
  # organization already holds the domain. Validating before the lookup spares
  # the lookup when the domain could never be verified anyway.
  def verify!
    return true if verified?

    self.verified_at = Time.current
    return true if valid? && published_in_dns? && save

    self.verified_at = nil
    false
  end

  private

  def published_in_dns?
    Resolv::DNS.open do |dns|
      dns.getresources(domain, Resolv::DNS::Resource::IN::TXT).flat_map(&:strings).include?(txt_record)
    end
  rescue Resolv::ResolvError, Resolv::ResolvTimeout, IOError, SocketError
    false
  end

  # The message is the connection's, since the remedy is the same: sign in
  # through the IdP before enforcement can reach your own address.
  def verifying_must_not_lock_out_current_session
    return unless sso_connection.locks_out?(Current.session, verifying: domain)

    errors.add(:base, :sign_in_through_sso_first, message: sso_connection.errors.generate_message(:enforced, :sign_in_through_sso_first))
  end

  def verified_domain_is_not_claimed_elsewhere
    errors.add(:domain, :taken) if self.class.verified.where(domain: domain).where.not(id: id).exists?
  end
end
