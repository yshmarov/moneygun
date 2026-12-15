# frozen_string_literal: true

require "test_helper"

class Integrations::SweepJobTest < ActiveJob::TestCase
  setup do
    @endpoint = organizations(:one).webhook_endpoints.create!(name: "Test", url: "https://receiver.example", events: ["project.updated"])
  end

  test "recovers lost dispatches and deliveries only for organizations still delivering" do
    blocked = organizations(:two).webhook_endpoints.create!(name: "Blocked", url: "https://receiver.example", events: ["project.updated"])
    Flipper.enable(:integrations_blocked, organizations(:two))
    lost = [@endpoint, blocked].map do |endpoint|
      event = endpoint.owner.integration_events.create!(event_type: "webhook.test", data: {})
      delivery = endpoint.webhook_deliveries.create!(integration_event: event, generation: 1, next_attempt_at: 1.minute.ago, status: "delivering", locked_at: 3.minutes.ago)
      [event, delivery]
    end
    clear_enqueued_jobs
    Integrations::SweepJob.perform_now

    assert_enqueued_with(job: Integrations::DispatchJob, args: [lost[0][0].id])
    assert_enqueued_with(job: Integrations::DeliveryJob, args: [lost[0][1].id])
    assert_equal 2, enqueued_jobs.size
  ensure
    Flipper.disable(:integrations_blocked)
  end

  test "retention removes snapshots deliveries and attempts together" do
    event = organizations(:one).integration_events.create!(event_type: "webhook.test", data: {}, created_at: 31.days.ago, dispatched_at: 31.days.ago)
    delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: 1, next_attempt_at: Time.current)
    attempt = delivery.webhook_attempts.create!(number: 1)
    Integrations::SweepJob.perform_now

    assert_not IntegrationEvent.exists?(event.id)
    assert_not WebhookDelivery.exists?(delivery.id)
    assert_not WebhookAttempt.exists?(attempt.id)
  end
end
