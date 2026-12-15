# frozen_string_literal: true

require "test_helper"

class WebhookMailerTest < ActionMailer::TestCase
  setup do
    @organization = organizations(:one)
    @user = users(:one)
    @endpoint = @organization.webhook_endpoints.create!(name: "Private label", url: "https://receiver.example/secret-destination", events: ["project.created"])
    event = @organization.integration_events.create!(event_type: "webhook.test", data: { organization_id: @organization.to_param }, dispatched_at: Time.current)
    delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current, status: "failed")
    @endpoint.record_delivery_result!(delivery)
    @notification = @endpoint.failure_alerts.sole.notifications.sole
  end

  test "email contains only a generic warning and protected link in the recipient locale" do
    @user.update!(locale: "fr")
    mail = WebhookMailer.with(recipient: @user, organization: @organization).failure(@notification)

    assert_equal [@user.email], mail.to
    assert_equal I18n.t("integrations.webhooks.failure_subject", locale: :fr), mail.subject
    body = mail.body.decoded

    assert_includes body, Rails.application.routes.url_helpers.organization_webhook_path(@organization, @endpoint)
    [@endpoint.name, @endpoint.url, @endpoint.secret, project_management_projects(:one).name].each do |private_value|
      assert_not_includes body, private_value
    end
  end

  test "Noticed delivers the persisted alert through the email adapter" do
    perform_enqueued_jobs only: Noticed::EventJob
    assert_emails 1 do
      perform_enqueued_jobs only: Noticed::DeliveryMethods::Email
    end
    assert_equal [@user.email], ActionMailer::Base.deliveries.last.to
  end

  test "queued email is suppressed after recovery, a pause or deletion" do
    Flipper.enable(:integrations_paused)
    assert_no_emails { WebhookMailer.with(recipient: @user).failure(@notification).deliver_now }
    Flipper.disable(:integrations_paused)
    @endpoint.rotate_secret!
    assert_no_emails { WebhookMailer.with(recipient: @user).failure(@notification).deliver_now }
    @endpoint.destroy!
    assert_no_emails { WebhookMailer.with(recipient: @user).failure(@notification).deliver_now }
  end
end
