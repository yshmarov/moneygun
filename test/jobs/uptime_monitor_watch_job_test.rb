# frozen_string_literal: true

require "test_helper"

class UptimeMonitorWatchJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @cache }

  test "stays quiet until the monitor has called once" do
    assert_no_enqueued_emails { UptimeMonitorWatchJob.perform_now }
  end

  test "alerts once when the monitor goes silent, and once when it resumes" do
    travel_to(Time.utc(2026, 12, 8, 10, 0)) { UptimeMonitorWatchJob.seen! }
    travel_to(Time.utc(2026, 12, 8, 10, 10)) { assert_no_enqueued_emails { UptimeMonitorWatchJob.perform_now } }
    travel_to(Time.utc(2026, 12, 8, 10, 20)) { assert_enqueued_emails(1) { 2.times { UptimeMonitorWatchJob.perform_now } } }
    travel_to(Time.utc(2026, 12, 8, 10, 25)) do
      UptimeMonitorWatchJob.seen!
      assert_enqueued_emails(1) { 2.times { UptimeMonitorWatchJob.perform_now } }
    end
    perform_enqueued_jobs
    silent, resumed = ActionMailer::Base.deliveries.last(2)

    assert_equal ["[Moneygun] The uptime monitor stopped checking", "[Moneygun] The uptime monitor is checking again"], [silent, resumed].map(&:subject)
    assert_includes silent.body.decoded, "Its last check was at 8 Dec 10:00 UTC."
    assert_includes silent.body.decoded, "/healthcheck"
    assert_includes resumed.body.decoded, "8 Dec 10:25 UTC, after 25 minutes without checks."
  end
end
