# frozen_string_literal: true

require "test_helper"

class Oauth::Application::PurgeJobTest < ActiveJob::TestCase
  test "deletes registrations nobody connected within 30 days" do
    recent, stale, connected = %w[Recent Stale Connected].map do |name|
      Oauth::Application.create!(name:, redirect_uri: "https://assistant.example/callback", confidential: false)
    end
    Oauth::Connection.authorize!(user: users(:one), application: connected, scopes: %w[projects:read], organizations: [organizations(:one)]).revoke!
    Oauth::Application.where(id: [stale, connected]).update_all(created_at: 31.days.ago) # rubocop:disable Rails/SkipsModelValidations

    Oauth::Application::PurgeJob.perform_now

    assert_equal [recent, connected], Oauth::Application.order(:id).to_a
  end

  test "is scheduled" do
    assert_includes Rails.application.config.good_job.cron.values.pluck(:class), "Oauth::Application::PurgeJob"
  end
end
