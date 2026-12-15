# frozen_string_literal: true

require "test_helper"

class PgHero::CleanStatsJobTest < ActiveJob::TestCase
  test "drops query stats past PgHero's retention and keeps recent ones" do
    PgHero::QueryStats.create!(database: "primary", total_time: 1, calls: 1, captured_at: 15.days.ago)
    recent = PgHero::QueryStats.create!(database: "primary", total_time: 1, calls: 1, captured_at: 1.day.ago)

    PgHero::CleanStatsJob.perform_now

    assert_equal [recent], PgHero::QueryStats.all.to_a
  end
end
