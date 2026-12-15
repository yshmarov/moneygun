# frozen_string_literal: true

# The AppSignal subscriber for "deliver.webhooks" (see config/initializers/webhooks.rb).
# The core publishes through ActiveSupport::Notifications and never names AppSignal,
# so an app without AppSignal, or with it inactive, records nothing and loses nothing.
class Integrations::WebhookMetrics
  def self.record(duration:, queue_delay:, attempt:, code:, error:)
    return unless defined?(Appsignal) && Appsignal.active?

    result = code&.between?(200, 299) ? "success" : "failure"
    reason = if error.in?(%w[connection_failed unsafe_destination])
               error
             else
               (code ? "http" : "interrupted")
             end
    tags = { result:, reason: }
    Appsignal.increment_counter("integrations.webhook.attempts", 1, tags) # rubocop:disable Rails/SkipsModelValidations
    Appsignal.increment_counter("integrations.webhook.retries", 1, tags) if attempt > 1 # rubocop:disable Rails/SkipsModelValidations
    Appsignal.add_distribution_value("integrations.webhook.duration_ms", duration * 1_000, tags)
    Appsignal.add_distribution_value("integrations.webhook.queue_delay_ms", queue_delay * 1_000)
  rescue StandardError
    Rails.logger.warn("Integration webhook metrics could not be recorded")
  end
end
