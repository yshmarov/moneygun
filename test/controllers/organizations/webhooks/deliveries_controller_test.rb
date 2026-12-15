# frozen_string_literal: true

require "test_helper"

class Organizations::Webhooks::DeliveriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @endpoint = @organization.webhook_endpoints.create!(name: "Slack", url: "https://receiver.example/events", events: ["project.created"])
    event = @organization.integration_events.create!(event_type: "webhook.test", data: {}, dispatched_at: Time.current)
    @delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current, status: "failed")
    sign_in users(:one)
  end

  test "an administrator retries a failed delivery from the webhook page after fresh authentication" do
    post retry_organization_webhook_delivery_path(@organization, @endpoint, @delivery)

    assert_redirected_to new_sudo_path
    authenticate_sudo users(:one)
    post retry_organization_webhook_delivery_path(@organization, @endpoint, @delivery)

    assert_redirected_to organization_webhook_path(@organization, @endpoint)
    assert_predicate @delivery.reload, :pending?
  end

  test "the delivery list is an API resource only" do
    get organization_webhook_deliveries_path(@organization, @endpoint)

    assert_response :not_acceptable
  end
end
