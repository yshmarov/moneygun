# frozen_string_literal: true

require "test_helper"

class HealthChecksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    @checks = Allgood.configuration.checks
    @original_checks = @checks.dup
  end

  teardown do
    Rails.cache = @cache
    @checks.replace(@original_checks)
  end

  test "names failing checks without their messages, which go to the log" do
    use_checks(check("Database works") { make_sure false, "row 42 was unreadable" }, check("Cache works") { make_sure true })
    Rails.logger.expects(:warn).with(regexp_matches(/\AHealth check failed: Database works: row 42 was unreadable/))
    fetch

    assert_response :service_unavailable
    assert_equal({ "status" => "error", "failing" => ["Database works"] }, response.parsed_body)
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_in_delta Time.current, Rails.cache.read(UptimeMonitorWatchJob::SEEN_KEY), 1.second
  end

  test "answers ok when every check passes" do
    use_checks(check("Cache works") { make_sure true })
    fetch

    assert_response :success
    assert_equal({ "status" => "ok", "failing" => [] }, response.parsed_body)
  end

  test "needs the monitor's token, and an API token is not one" do
    api_token = users(:one).access_tokens.create!(name: "Script", scopes: %w[projects:read]).token
    ["wrong", "", api_token].each do |token|
      fetch(token:)

      assert_response :unauthorized
    end
    assert_nil Rails.cache.read(UptimeMonitorWatchJob::SEEN_KEY)
  end

  test "does not exist until the monitor token is set" do
    fetch(configured: nil)

    assert_response :not_found
  end

  private

  def fetch(token: "secret", configured: "secret")
    with_env("UPTIME_MONITOR_TOKEN" => configured) do
      get health_check_path, headers: { "Authorization" => ActionController::HttpAuthentication::Token.encode_credentials(token) }
    end
  end

  def check(name, &block) = { name:, block:, timeout: 10, options: {}, status: :active }

  def use_checks(*checks) = @checks.replace(checks)
end
