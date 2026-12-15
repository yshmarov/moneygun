# frozen_string_literal: true

# A POST retried with the same Idempotency-Key replays its first outcome instead
# of acting twice. Only outcomes a retry should repeat are kept: successes and
# validation errors. Anything else releases the key so the request can run again.
class Integrations::IdempotencyKey < ApplicationRecord
  RETENTION = 24.hours
  LEASE = 1.minute
  REPLAYABLE = ->(status) { status.between?(200, 299) || status == 422 }
  self.table_name = "api_idempotency_keys"

  encrypts :response_body
  validates :credential, :key, :request_digest, presence: true
  validates :key, length: { maximum: 255 }

  # Returns [:execute | :replay | :reused | :in_progress, record].
  def self.claim(credential:, key:, request_digest:, reclaim: true)
    record = create_or_find_by!(credential:, key:) { it.request_digest = request_digest }
    return [:reused, record] unless record.request_digest == request_digest
    return [:replay, record] if record.response_status
    return [:execute, record] if record.previously_new_record?
    return [:in_progress, record] unless reclaim

    # The first attempt never finished: its worker died or its response was lost.
    taken = where(id: record.id, response_status: nil).where(updated_at: ...LEASE.ago).update_all(updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    [taken == 1 ? :execute : :in_progress, record]
  end

  def finish(status, body)
    REPLAYABLE.call(status) ? update!(response_status: status, response_body: body) : destroy!
  end
end
