# frozen_string_literal: true

# What a personal and an organization access token share: a digest-only secret
# that is shown once, a fixed lifetime and scope list, an active-token cap, and
# activity diagnostics. Whatever else authenticates API calls (an OAuth
# connection, say) answers the same questions: refusal_code, scopes, reference,
# audit_reference, record_activity and actor_kind.
module ApiCredential
  extend ActiveSupport::Concern

  include ApiActivity

  ACTIVE_LIMIT = 20
  LIFETIME = 90.days

  included do
    attr_reader :token

    before_validation :generate_token, on: :create
    before_validation -> { scopes&.reject!(&:blank?) }
    validates :name, presence: true, length: { maximum: 100 }
    validates :token_digest, presence: true, uniqueness: true
    validates :expires_at, :token_last_four, presence: true
    validate :valid_scopes, on: :create
    attr_readonly :token_digest, :expires_at, :scopes
    before_create :enforce_active_limit
    after_create -> { Integrations.audit!("integration.token_created", organization: audit_organization, **audit_reference, scopes:) }

    scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }
  end

  class_methods do
    def identify(token)
      return unless token.to_s.match?(token_pattern)

      find_by(token_digest: Digest::SHA256.hexdigest(token))
    end

    def authenticate(token)
      identify(token)&.then { it if it.usable? }
    end

    def token_pattern
      @token_pattern ||= /\A#{self::PREFIX}[A-Za-z0-9_-]{43}\z/
    end
  end

  def refusal_code
    return "revoked" if revoked_at?

    "expired" unless expires_at.future?
  end

  def usable?
    refusal_code.nil?
  end

  def status
    return :revoked if revoked_at?

    expires_at.future? ? :active : :expired
  end

  def reload(...)
    @token = nil
    super
  end

  def serializable_hash(options = nil)
    super.except("token", "token_digest")
  end

  # Personal and organization tokens live in separate tables, so an ID alone is ambiguous.
  def reference
    "#{credential_type}:#{id}"
  end

  def audit_reference
    { token_id: to_param, token_type: credential_type }
  end

  # The audit actor kind of a request made with this credential.
  def actor_kind = "api"

  def revoke!
    return if revoked_at?

    transaction do
      update!(revoked_at: Time.current)
      Integrations.audit!("integration.token_revoked", organization: audit_organization, **audit_reference)
    end
  end

  private

  def generate_token
    @token = "#{self.class::PREFIX}#{SecureRandom.urlsafe_base64(32)}"
    self.token_digest = Digest::SHA256.hexdigest(@token)
    self.token_last_four = @token.last(4)
    self.expires_at = LIFETIME.from_now
  end

  def valid_scopes
    errors.add(:scopes, :invalid) unless scopes.present? && (scopes - self.class::SCOPES).empty?
  end

  def enforce_active_limit
    owner = active_limit_owner
    owner.class.where(id: owner.id).lock.pick(:id)
    return if self.class.active.where(active_limit_scope).count < ACTIVE_LIMIT

    errors.add(:base, I18n.t("integrations.tokens.limit", limit: ACTIVE_LIMIT))
    throw :abort
  end
end
