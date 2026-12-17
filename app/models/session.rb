# frozen_string_literal: true

class Session < ApplicationRecord
  TOUCH_LAST_SEEN_INTERVAL = 15.minutes
  IDLE_TIMEOUT = 14.days
  # Activity alone must not keep a session open: a stolen cookie in daily use
  # would otherwise never end.
  MAX_LIFETIME = 90.days

  belongs_to :user

  # Plaintext column, kept only for the previous release during deploy.
  self.ignored_columns += ["token"]

  # A random token rather than the (signed) primary key: ids come back into use
  # after a backup restore, and a stale cookie would then resume someone else's
  # session. Only its digest is stored, so a leaked row can't be replayed.
  attr_accessor :token

  before_create :generate_token
  after_create_commit -> { OperatorAlert.admin_signed_in(self) }, if: -> { user.admin? }
  # Open tabs reconnect at once; this session's are then refused.
  after_destroy_commit -> { ActionCable.server.remote_connections.where(current_session: self).disconnect }

  scope :expired, -> { where("COALESCE(last_seen_at, created_at) < ?", IDLE_TIMEOUT.ago).or(where(created_at: ...MAX_LIFETIME.ago)) }

  def self.cleanup
    expired.delete_all
  end

  def self.resume_from_cookie(cookie_value, cookies: nil)
    session = for_cookie(cookie_value)
    return unless session

    if !session.live? || session.bypasses_enforced_sso?
      session.destroy
      cookies&.delete(:session_token)
      return
    end

    session.touch_last_seen
    session
  end

  def self.for_cookie(cookie_value)
    return nil if cookie_value.blank?

    find_by(token_digest: digest(cookie_value))&.tap { it.token = cookie_value }
  end

  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end

  def touch_last_seen
    return if last_seen_at && last_seen_at > TOUCH_LAST_SEEN_INTERVAL.ago

    update_column(:last_seen_at, Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def live?
    !expired? && user.can_authenticate?
  end

  def expired?
    (last_seen_at || created_at) < IDLE_TIMEOUT.ago || created_at < MAX_LIFETIME.ago
  end

  def sso? = authentication["method"] == "sso"

  # Checked on every resume rather than when enforcement is switched on, since
  # it also takes effect by enabling a connection, verifying another domain, or
  # redeeming a code issued just before. An emailed-code session must not
  # outlive any of them.
  def bypasses_enforced_sso?
    !sso? && SsoConnection.enforced_for_email(user.email).present?
  end

  def cookie_expires_at
    [IDLE_TIMEOUT.from_now, created_at + MAX_LIFETIME].min
  end

  def browser
    @browser ||= Browser.new(user_agent.to_s)
  end

  def browser_name
    browser.name.presence unless browser.unknown?
  end

  PLATFORM_NAMES = { ios: "iOS", android: "Android", mac: "macOS", windows: "Windows", linux: "Linux", chrome_os: "ChromeOS" }.freeze

  def platform_name
    PLATFORM_NAMES.find { |key, _| browser.platform.public_send(:"#{key}?") }&.last
  end

  def mobile?
    browser.device.mobile? || browser.device.tablet?
  end

  private

  def generate_token
    self.token = SecureRandom.base58(32)
    self.token_digest = self.class.digest(token)
  end
end
