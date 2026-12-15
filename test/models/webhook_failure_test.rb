# frozen_string_literal: true

require "test_helper"

class WebhookFailureTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @organization = organizations(:one)
    @membership = @organization.memberships.create!(user: users(:unassociated), role: "admin")
    @endpoint = @organization.webhook_endpoints.create!(name: "Sensitive endpoint name", url: "https://receiver.example/private-credential", events: ["project.created"])
  end

  test "terminal failures persist one alert per episode without disabling the endpoint" do
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    2.times { delivery.deliver! }
    @endpoint.reload
    alert = @endpoint.failure_alerts.sole

    assert_predicate @endpoint, :failure_started_at?
    assert_predicate @endpoint, :enabled?
    assert_equal [users(:one).id, users(:unassociated).id].sort, alert.notifications.pluck(:recipient_id).sort
    assert_empty alert.params
    assert_equal alert.id, @endpoint.failure_alert_id
    assert_predicate @endpoint, :failure_alert_enqueued_at?
    assert_no_difference -> { AuditLog.where(action: "integration.webhook_updated").count } do
      @endpoint.record_delivery_result!(@endpoint.webhook_deliveries.last)
    end
  end

  test "transient failures do not warn and successful retries reset the episode" do
    freeze_time
    attempt = delivery
    Webhooks::Transport.any_instance.stubs(:deliver).returns(503)
    attempt.deliver!

    assert_nil @endpoint.reload.failure_started_at
    attempt.update!(attempts: 6, next_attempt_at: Time.current)
    attempt.deliver!

    assert_predicate @endpoint.reload, :failure_started_at?
    old_notification = @endpoint.failure_alerts.sole.notifications.first
    attempt.retry_delivery!

    assert_predicate @endpoint.reload, :failure_started_at?
    Webhooks::Transport.any_instance.stubs(:deliver).returns(204)
    attempt.deliver!

    assert_nil @endpoint.reload.failure_started_at
    assert_nil @endpoint.failure_alert_id
    assert_not old_notification.deliverable?
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    delivery.deliver!

    assert_equal 2, @endpoint.failure_alerts.count
    assert_not old_notification.deliverable?
  end

  test "obsolete generations and late leases cannot change endpoint health" do
    attempt = delivery
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    attempt.deliver!
    @endpoint.reload.rotate_secret!

    assert_nil @endpoint.reload.failure_started_at
    assert_no_difference "WebhookEndpoint::FailureNotifier.count" do
      @endpoint.record_delivery_result!(attempt)
    end
    attempt = delivery
    first_transport = mock
    recovered_transport = mock
    Webhooks::Transport.stubs(:new).returns(first_transport, recovered_transport)
    recovered_transport.expects(:deliver).returns(204)
    first_transport.expects(:deliver).with do |*_args|
      travel_to 3.minutes.from_now do
        WebhookDelivery.find(attempt.id).deliver!
      end
      true
    end.raises(Webhooks::Transport::UnsafeDestination)
    attempt.deliver!

    assert_nil @endpoint.reload.failure_started_at
    assert_predicate attempt.reload, :delivered?
  end

  test "stale configuration editors advance the persisted generation and clear new failures" do
    first_editor = @organization.webhook_endpoints.find(@endpoint.id)
    second_editor = @organization.webhook_endpoints.find(@endpoint.id)
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    delivery.deliver!
    notification = @endpoint.failure_alerts.sole.notifications.first
    first_editor.update!(url: "https://replacement.example/events")

    assert_nil @endpoint.reload.failure_started_at
    assert_not notification.deliverable?
    second_editor.update!(events: ["project.deleted"])

    assert_equal 3, @endpoint.reload.generation
    assert_equal "https://replacement.example/events", @endpoint.url
  end

  test "alert recipients exclude other tenants and email rechecks current access and health" do
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    delivery.deliver!
    notification = @endpoint.failure_alerts.sole.notifications.find_by!(recipient: @membership.user)

    assert_predicate notification, :deliverable?
    @membership.update!(deactivated_at: Time.current)

    assert_not notification.deliverable?
    notification = @endpoint.failure_alerts.sole.notifications.find_by!(recipient: users(:one))
    Flipper.enable(:integrations_paused)

    assert_not notification.deliverable?
    Flipper.disable(:integrations_paused)
    @endpoint.update!(enabled: false)

    assert_not notification.deliverable?
    assert_nil @endpoint.reload.failure_started_at
  end

  test "queue outage leaves a durable alert for the upkeep job without duplicate notifications" do
    Noticed::EventJob.stubs(:perform_later).raises(ActiveJob::EnqueueError, "queue unavailable")
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    delivery.deliver!

    assert_predicate @endpoint.reload, :failure_started_at?
    assert_nil @endpoint.failure_alert_enqueued_at
    Noticed::EventJob.unstub(:perform_later)
    assert_no_difference "Noticed::Notification.count" do
      assert_enqueued_with(job: Noticed::EventJob) do
        Integrations::UpkeepJob.perform_now
      end
    end
    assert_predicate @endpoint.reload, :failure_alert_enqueued_at?
    assert_no_enqueued_jobs only: Noticed::EventJob do
      Integrations::UpkeepJob.perform_now
    end
  end

  test "rollback persists neither health nor notifications and endpoint deletion removes alerts" do
    attempt = delivery
    attempt.update!(status: "failed")
    assert_no_difference "Noticed::Notification.count" do
      assert_no_enqueued_jobs only: Noticed::EventJob do
        WebhookEndpoint.transaction do
          @endpoint.record_delivery_result!(attempt)
          raise ActiveRecord::Rollback
        end
      end
    end
    assert_nil @endpoint.reload.failure_started_at
    @endpoint.record_delivery_result!(attempt)
    ids = @endpoint.failure_alerts.sole.notifications.pluck(:id)
    @endpoint.destroy!

    assert_not Noticed::Notification.exists?(id: ids)
  end

  private

  def delivery
    event = @organization.integration_events.create!(event_type: "webhook.test", data: { organization_id: @organization.to_param }, dispatched_at: Time.current)
    @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current)
  end
end
