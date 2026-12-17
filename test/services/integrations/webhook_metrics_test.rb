# frozen_string_literal: true

require "test_helper"

class Integrations::WebhookMetricsTest < ActiveSupport::TestCase
  test "the delivery notification reaches the metrics subscriber" do
    Integrations::WebhookMetrics.expects(:record).with(duration: instance_of(Float), queue_delay: 0, attempt: 1, code: 204, error: nil)

    ActiveSupport::Notifications.instrument("deliver.webhooks", queue_delay: 0, attempt: 1, code: 204) { |payload| payload }
  end

  test "an attempt is logged with its outcome and measurements" do
    Rails.logger.expects(:info).with("webhook_attempt result=failure reason=connection_failed attempt=2 duration_ms=500 queue_delay_ms=2000")

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 2, code: nil, error: "connection_failed")
  end

  test "unknown error details stay out of the log" do
    Rails.logger.expects(:info).with("webhook_attempt result=failure reason=interrupted attempt=1 duration_ms=500 queue_delay_ms=2000")

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 1, code: nil, error: "secret diagnostic")
  end
end
