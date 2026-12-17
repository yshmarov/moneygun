# frozen_string_literal: true

# Every reported error is also kept in our own database, at /errors, so an app
# needs no outside monitoring supplier to see them.
#
# Work that sets a private namespace is never recorded: webhook delivery can
# carry receiver URLs, which hold credentials (config/initializers/webhooks.rb).
# An error reporter you add should read the same namespace and do likewise.
SolidErrors.ignore_if = ->(context:, **) { context[:namespace] == "integration_delivery" }

ActiveSupport::Notifications.subscribe(/\Aerror_(created|reopened)\.solid_errors\z/) do |event|
  next unless Rails.env.production?

  OperatorAlert.error_opened(event.payload[:error], reopened: event.name.start_with?("error_reopened"))
end
