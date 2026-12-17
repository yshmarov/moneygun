# frozen_string_literal: true

require "test_helper"

class OverdueCronJobsTest < ActiveSupport::TestCase
  SCHEDULE = {
    purge: { cron: "0 3 * * *", class: "PurgeJob" },
    sweep: { cron: "*/10 * * * *", class: "SweepJob" },
    monthly: { cron: "0 3 1 * *", class: "MonthlyJob" }
  }.freeze

  setup { travel_to Time.utc(2026, 12, 17, 12, 0) }

  test "a job is overdue when its last due run never finished" do
    ran "purge", at: Time.utc(2026, 12, 16, 3)
    due_run = ran("purge", at: Time.utc(2026, 12, 17, 3), finished: false)
    ran "sweep", at: Time.utc(2026, 12, 17, 11, 50)
    ran "monthly", at: Time.utc(2026, 12, 1, 3)

    assert_equal %w[purge], overdue

    due_run.update!(finished_at: Time.current)

    assert_empty overdue
  end

  test "a run due within the past hour may still be working" do
    ran "purge", at: Time.utc(2026, 12, 16, 3)

    travel_to Time.utc(2026, 12, 17, 3, 59)

    assert_empty overdue

    travel_to Time.utc(2026, 12, 17, 4, 1)

    assert_equal %w[purge], overdue
  end

  test "a job with no run on record is new, not overdue" do
    assert_empty overdue
  end

  test "every schedule of ours can be checked" do
    cron = Rails.application.config.good_job.cron
    cron.each_key { ran it.to_s, at: 1.year.ago }

    assert_equal cron.keys.map(&:to_s), OverdueCronJobs.keys
  end

  private

  def overdue
    OverdueCronJobs.keys(schedule: SCHEDULE)
  end

  def ran(key, at:, finished: true)
    GoodJob::Job.create!(cron_key: key, cron_at: at, finished_at: (at if finished), serialized_params: {})
  end
end
