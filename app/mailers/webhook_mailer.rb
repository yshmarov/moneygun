# frozen_string_literal: true

# Says only that a webhook is failing and where to look: never its name, URL or secret.
class WebhookMailer < ApplicationMailer
  def failure(notification)
    return unless notification.deliverable?

    @recipient = notification.recipient
    @organization = notification.record.organization
    @message = notification.message
    @action_url = notification.url
    mail(to: @recipient.email, subject: t("integrations.webhooks.failure_subject"))
  end
end
