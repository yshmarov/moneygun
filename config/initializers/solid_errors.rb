# frozen_string_literal: true

# Every reported error is also kept in our own database, at /errors. AppSignal
# runs beside it; an app that wants no monitoring supplier can drop AppSignal
# and still see its errors.
#
# Work that sets a private namespace is never recorded: webhook delivery can
# carry receiver URLs, which hold credentials (config/initializers/webhooks.rb).
class ErrorStore < SolidErrors::Subscriber
  PRIVATE_NAMESPACES = %w[integration_delivery].freeze

  def report(error, context:, **)
    return if PRIVATE_NAMESPACES.include?(context[:namespace])

    super
  end
end

Rails.error.subscribe(ErrorStore.new)

ActiveSupport::Notifications.subscribe(/\Aerror_(created|reopened)\.solid_errors\z/) do |event|
  next unless Rails.env.production?

  OperatorAlert.error_opened(event.payload[:error], reopened: event.name.start_with?("error_reopened"))
end
