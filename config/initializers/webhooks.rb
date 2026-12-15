# frozen_string_literal: true

# The webhook core reports every delivery attempt as "deliver.webhooks"; this
# is where the application chooses to measure it.
ActiveSupport::Notifications.subscribe("deliver.webhooks") do |event|
  payload = event.payload
  Integrations::WebhookMetrics.record(duration: event.duration / 1_000.0, queue_delay: payload[:queue_delay], attempt: payload[:attempt], code: payload[:code], error: payload[:error])
end

# Receiver URLs can carry credentials, so delivery work runs in its own namespace.
# AppSignal (config/appsignal.rb) and the error store (config/initializers/solid_errors.rb)
# ignore it. An error reporter you add should read the same namespace and do likewise.
Rails.application.config.to_prepare do
  Integrations::DeliveryJob.before_perform do
    Appsignal.set_namespace("integration_delivery") if defined?(Appsignal)
    Rails.error.set_context(namespace: "integration_delivery")
  end
end
