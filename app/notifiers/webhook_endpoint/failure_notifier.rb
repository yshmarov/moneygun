# frozen_string_literal: true

class WebhookEndpoint::FailureNotifier < ApplicationNotifier
  deliver_by :turbo_stream, class: "DeliveryMethods::TurboStream", if: -> { deliverable? }
  deliver_by :email do |config|
    config.mailer = "WebhookMailer"
    config.method = :failure
    config.args = -> { [self] }
    config.params = -> { { organization: record.organization } }
    config.if = -> { deliverable? }
  end

  notification_methods do
    def deliverable?
      endpoint = record&.reload
      endpoint&.enabled? && endpoint.failure_alert_id == event.id &&
        endpoint.failure_recipient?(recipient)
    rescue ActiveRecord::RecordNotFound
      false
    end

    def message
      t("integrations.webhooks.failure_message")
    end

    def url
      organization_webhook_url(record.organization, record) if record
    end

    def icon
      "svg/exclamation-triangle.svg"
    end
  end
end
