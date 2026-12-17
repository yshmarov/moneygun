# frozen_string_literal: true

# A job whose records can't load hasn't run any of its own code, so it is safe
# to retry even when its work isn't. Active Job reports a database that went
# away with the same error as a deleted record, which jobs discard.
module RetryUnloadedJob
  # The waits add up to six minutes, enough for a database restart.
  ATTEMPTS = 5

  # Held as names, not constants, so the list stays loadable wherever the pg
  # adapter isn't.
  CONNECTION_ERRORS = %w[
    ActiveRecord::ConnectionFailed
    ActiveRecord::ConnectionNotEstablished
    PG::ConnectionBad
    PG::UnableToSend
  ].freeze

  def rescue_with_handler(error)
    return super unless error.is_a?(ActiveJob::DeserializationError) && RetryUnloadedJob.connection_drop?(error)
    # Unhandled, so the job is recorded as failed and not quietly discarded.
    return if executions >= ATTEMPTS

    retry_job(wait: ((executions**4) + 2).seconds, error:)
    error
  end

  # Rails wraps the pg error, so whichever class identifies the drop can sit
  # anywhere in the cause chain.
  def self.connection_drop?(error)
    classes = CONNECTION_ERRORS.filter_map(&:safe_constantize)
    seen = []
    while error && seen.exclude?(error)
      return true if classes.any? { error.is_a?(it) }

      seen << error
      error = error.cause
    end
    false
  end
end
