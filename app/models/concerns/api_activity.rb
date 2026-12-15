# frozen_string_literal: true

# Throttled last-used, last-successful and last-refused timestamps for anything
# that authenticates API calls.
module ApiActivity
  ACTIVITY_INTERVAL = 1.minute
  REFUSAL_CODES = %w[expired revoked unavailable invalid_request rate_limited agreement_required two_factor_required forbidden insufficient_scope not_found validation_failed].freeze

  def record_activity(kind, code: nil)
    column = { used: :last_used_at, successful: :last_successful_at, refused: :last_refused_at }.fetch(kind)
    raise ArgumentError if kind == :refused && !code.in?(REFUSAL_CODES)

    now = Time.current
    return if self[column] && self[column] > now - ACTIVITY_INTERVAL

    changes = { column => now }
    changes[:last_refusal_code] = code if kind == :refused
    self.class.where(id:).where("#{column} IS NULL OR #{column} <= ?", now - ACTIVITY_INTERVAL).update_all(changes) # rubocop:disable Rails/SkipsModelValidations
  rescue ActiveRecord::ActiveRecordError
    Rails.logger.warn("Integration token activity could not be recorded")
  end
end
