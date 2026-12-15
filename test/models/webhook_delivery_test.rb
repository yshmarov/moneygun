# frozen_string_literal: true

require "test_helper"

class WebhookDeliveryTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @organization = organizations(:one)
    @membership = @organization.memberships.create!(user: users(:unassociated), role: "admin")
    @endpoint = @organization.webhook_endpoints.create!(name: "Test", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    @event = @organization.integration_events.create!(event_type: "project.created", data: ProjectManagement::ProjectRepresentation.snapshot(project_management_projects(:one)))
    @event.dispatch!
    @delivery = @event.webhook_deliveries.sole
  end

  test "delivery cannot join an endpoint to another organization's event" do
    event = organizations(:two).integration_events.create!(event_type: "webhook.test", data: {})
    delivery = @endpoint.webhook_deliveries.new(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current)

    assert_not delivery.valid?
    assert_predicate delivery.errors[:integration_event], :present?
  end

  test "committed test deliveries and manual retries enqueue immediately and rollback does not enqueue" do
    event = @organization.integration_events.create!(event_type: "webhook.test", data: {})
    delivery = nil
    assert_enqueued_with job: Integrations::DeliveryJob do
      delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current)
    end
    delivery.update!(status: "failed")
    assert_enqueued_with job: Integrations::DeliveryJob, args: [delivery.id] do
      delivery.retry_delivery!
    end
    assert_no_enqueued_jobs only: Integrations::DeliveryJob do
      WebhookDelivery.transaction do
        @delivery.update!(status: "failed")
        @delivery.retry_delivery!
        raise ActiveRecord::Rollback
      end
    end
  end

  test "enqueue failure leaves committed delivery available for recovery" do
    event = @organization.integration_events.create!(event_type: "webhook.test", data: {})
    Integrations::DeliveryJob.stubs(:set).raises(RuntimeError, "queue unavailable")
    Rails.logger.expects(:warn).with("Webhook delivery awaits dispatch")
    delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current)

    assert_includes WebhookDelivery.due, delivery
  end

  test "a monitoring failure cannot turn an accepted delivery into a retry" do
    Webhooks::Transport.any_instance.expects(:deliver).once.returns(204)
    Appsignal.stubs(:active?).returns(true)
    Appsignal.stubs(:increment_counter).raises(StandardError, "private monitoring diagnostic")
    Rails.logger.expects(:warn).with("Integration webhook metrics could not be recorded")
    @delivery.deliver!

    assert_predicate @delivery.reload, :delivered?
    assert_equal 1, @delivery.webhook_attempts.count
  end

  test "successful delivery records status without a receiver body and duplicate jobs do not resend" do
    Integrations::WebhookMetrics.expects(:record).once.with do |**metrics|
      metrics[:code] == 204 && metrics[:error].nil? && metrics[:duration] >= 0 && metrics[:queue_delay] >= 0 && metrics[:attempt] == 1
    end
    Webhooks::Transport.any_instance.expects(:deliver).once.with(@event.payload, event_id: @event.to_param).returns(204)
    2.times { @delivery.deliver! }

    assert_predicate @delivery.reload, :delivered?
    assert_equal 204, @delivery.webhook_attempts.sole.response_code
    assert_predicate @delivery, :delivered_at?
  end

  test "transient failure backs off and keeps the same event id" do
    Integrations::WebhookMetrics.expects(:record).with do |**metrics|
      metrics[:code] == 503 && metrics[:attempt] == 1
    end
    Webhooks::Transport.any_instance.stubs(:deliver).returns(503)
    @delivery.deliver!

    assert_predicate @delivery.reload, :pending?
    assert_equal 1, @delivery.attempts
    assert_in_delta 1.minute.from_now, @delivery.next_attempt_at, 1.second
    retry_job = enqueued_jobs.select { it[:job] == Integrations::DeliveryJob && it[:args] == [@delivery.id] }.last

    assert_in_delta @delivery.next_attempt_at.to_f, retry_job[:at], 1, "retry is scheduled for its due time, not left to the sweep"
    travel_to @delivery.next_attempt_at + 1.second do
      Integrations::WebhookMetrics.expects(:record).with do |**metrics|
        metrics[:code] == 200 && metrics[:attempt] == 2 && metrics[:queue_delay].between?(0, 1)
      end
      Webhooks::Transport.any_instance.stubs(:deliver).returns(200)
      @delivery.deliver!

      assert_predicate @delivery.reload, :delivered?
      assert_equal 2, @delivery.webhook_attempts.count
    end
  end

  test "connection failure exhausts retries and can be manually retried" do
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::DeliveryError)
    7.times { travel_to(@delivery.reload.next_attempt_at + 1.second) { @delivery.deliver! } }

    assert_predicate @delivery.reload, :failed?
    assert_equal "connection_failed", @delivery.error_code
    @delivery.retry_delivery!

    assert_predicate @delivery.reload, :pending?
  end

  test "a manual retry after fixing the endpoint delivers to the current configuration" do
    @delivery.update!(status: "failed", attempts: 7)
    @endpoint.update!(url: "https://fixed.example/events")
    @delivery.retry_delivery!
    Webhooks::Transport.any_instance.expects(:deliver).returns(204)
    @delivery.deliver!

    assert_predicate @delivery.reload, :delivered?
  end

  test "unsafe destinations fail permanently" do
    Integrations::WebhookMetrics.expects(:record).with do |**metrics|
      metrics[:error] == "unsafe_destination" && metrics[:code].nil?
    end
    Webhooks::Transport.any_instance.stubs(:deliver).raises(Webhooks::Transport::UnsafeDestination)
    @delivery.deliver!

    assert_predicate @delivery.reload, :failed?
    assert_equal "unsafe_destination", @delivery.error_code
  end

  test "an endpoint disabled behind the generation check still cancels before any network request" do
    Integrations::WebhookMetrics.expects(:record).never
    @endpoint.update_columns(enabled: false) # rubocop:disable Rails/SkipsModelValidations
    Webhooks::Transport.any_instance.expects(:deliver).never
    @delivery.deliver!

    assert_predicate @delivery.reload, :cancelled?
  end

  test "an organization-owned endpoint keeps delivering after the admin who created it leaves" do
    @membership.update!(deactivated_at: Time.current)
    Webhooks::Transport.any_instance.expects(:deliver).returns(204)
    @delivery.deliver!

    assert_predicate @delivery.reload, :delivered?
  end

  test "a late response cannot overwrite a recovered delivery" do
    first_transport = mock
    recovery_transport = mock
    Webhooks::Transport.stubs(:new).returns(first_transport, recovery_transport)
    recovery_transport.expects(:deliver).returns(200)
    first_transport.expects(:deliver).with do |*_arguments|
      travel_to 3.minutes.from_now do
        WebhookDelivery.find(@delivery.id).deliver!
      end
      true
    end.returns(503)
    @delivery.deliver!

    assert_predicate @delivery.reload, :delivered?
    assert_equal 200, @delivery.response_code
    assert_equal [200, 503], @delivery.webhook_attempts.order(:number).pluck(:response_code)
  end

  test "endpoint changes invalidate queued delivery" do
    @endpoint.rotate_secret!
    Webhooks::Transport.any_instance.expects(:deliver).never
    @delivery.deliver!

    assert_predicate @delivery.reload, :cancelled?
  end

  test "a delivery cancelled by a configuration change can be retried against the new configuration" do
    @endpoint.rotate_secret!
    @delivery.deliver!
    @delivery.retry_delivery!

    assert_predicate @delivery.reload, :pending?
    assert_equal @endpoint.reload.generation, @delivery.generation
  end

  test "a pause holds delivery and stale worker leases are recoverable" do
    Flipper.enable(:integrations_paused)
    @delivery.deliver!

    assert_predicate @delivery.reload, :pending?
    Flipper.disable(:integrations_paused)
    @delivery.update!(status: "delivering", locked_at: 3.minutes.ago)
    Webhooks::Transport.any_instance.expects(:deliver).returns(200)
    @delivery.deliver!

    assert_predicate @delivery.reload, :delivered?
  end
end
