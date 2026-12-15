# frozen_string_literal: true

require "test_helper"

class Integrations::WebhookMetricsTest < ActiveSupport::TestCase
  setup { Appsignal.stubs(:active?).returns(true) }

  test "nothing is recorded, and nothing can fail, while AppSignal is inactive" do
    Appsignal.stubs(:active?).returns(false)
    Appsignal.expects(:increment_counter).never
    Appsignal.expects(:add_distribution_value).never

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 2, code: 204, error: nil)
  end

  test "the delivery notification reaches the metrics subscriber" do
    Integrations::WebhookMetrics.expects(:record).with(duration: instance_of(Float), queue_delay: 0, attempt: 1, code: 204, error: nil)

    ActiveSupport::Notifications.instrument("deliver.webhooks", queue_delay: 0, attempt: 1, code: 204) { |payload| payload }
  end

  test "only aggregate outcome tags and measurements reach monitoring" do
    tags = { result: "failure", reason: "connection_failed" }
    Appsignal.expects(:increment_counter).with("integrations.webhook.attempts", 1, tags)
    Appsignal.expects(:increment_counter).with("integrations.webhook.retries", 1, tags)
    Appsignal.expects(:add_distribution_value).with("integrations.webhook.duration_ms", 500.0, tags)
    Appsignal.expects(:add_distribution_value).with("integrations.webhook.queue_delay_ms", 2000.0)

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 2, code: nil, error: "connection_failed")
  end

  test "instrumentation outages are swallowed without logging exception details" do
    Appsignal.stubs(:increment_counter).raises(StandardError, "private diagnostic")
    Rails.logger.expects(:warn).with("Integration webhook metrics could not be recorded")

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 1, code: 204, error: nil)
  end

  test "unknown error details cannot become monitoring tags" do
    tags = { result: "failure", reason: "interrupted" }
    Appsignal.expects(:increment_counter).with("integrations.webhook.attempts", 1, tags)
    Appsignal.expects(:increment_counter).with("integrations.webhook.retries", anything, anything).never
    Appsignal.expects(:add_distribution_value).with("integrations.webhook.duration_ms", 500.0, tags)
    Appsignal.expects(:add_distribution_value).with("integrations.webhook.queue_delay_ms", 2000.0)

    Integrations::WebhookMetrics.record(duration: 0.5, queue_delay: 2, attempt: 1, code: nil, error: "secret diagnostic")
  end
end
