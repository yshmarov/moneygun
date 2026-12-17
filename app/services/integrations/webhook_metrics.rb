# frozen_string_literal: true

# The subscriber for "deliver.webhooks" (see config/initializers/webhooks.rb): one
# log line per attempted send. Fixed tags and numbers only: no endpoint,
# organization or exception message.
class Integrations::WebhookMetrics
  def self.record(duration:, queue_delay:, attempt:, code:, error:)
    result = code&.between?(200, 299) ? "success" : "failure"
    reason = if error.in?(%w[connection_failed unsafe_destination])
               error
             else
               (code ? "http" : "interrupted")
             end
    Rails.logger.info("webhook_attempt result=#{result} reason=#{reason} attempt=#{attempt} " \
                      "duration_ms=#{(duration * 1_000).round} queue_delay_ms=#{(queue_delay * 1_000).round}")
  end
end
