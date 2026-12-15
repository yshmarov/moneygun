# frozen_string_literal: true

# AppSignal Ruby gem configuration
# Docs: https://docs.appsignal.com/ruby/configuration/options.html
#
# The push key comes from APPSIGNAL_PUSH_API_KEY only, and only deployed
# containers get it (env.secret in config/deploy.yml). It used to be read from
# credentials, which any machine holding the master key can decrypt, so every
# local RAILS_ENV=production boot reported its errors to the production app.
Appsignal.configure do |config|
  config.activate_if_environment("production") unless ENV.key?("APPSIGNAL_ACTIVE")
  config.name = Rails.application.config_for(:settings).dig(:site, :name)
  config.revision ||= ENV["APPSIGNAL_APP_REVISION"].presence || ENV["APP_REVISION"].presence || ENV["KAMAL_VERSION"].presence
  config.send_session_data = false
  # Probes call this every few seconds; each call would cost a request against
  # the plan's quota and say nothing.
  config.ignore_actions << "Rails::HealthController#show" << "HealthChecksController#show"

  # Webhook receiver URLs can carry credentials: keep delivery jobs out of AppSignal.
  config.ignore_namespaces << "integration_delivery"

  config.ignore_errors << "ActionDispatch::Http::MimeNegotiation::InvalidType"
end
