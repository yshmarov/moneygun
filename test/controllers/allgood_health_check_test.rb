# frozen_string_literal: true

require "test_helper"

class AllgoodHealthCheckTest < ActionDispatch::IntegrationTest
  STORAGE_CHECK = "Active Storage can write, read, and delete"

  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    @checks = Allgood.configuration.checks
    @original_checks = @checks.dup
    sign_in_as_admin users(:one)
  end

  teardown do
    Rails.cache = @cache
    @checks.replace(@original_checks)
  end

  test "an admin can open the health check page served by the mounted engine" do
    use_checks(check("Cache works") { make_sure true })

    get "/healthcheck", headers: { "Accept" => "application/json" }

    assert_response :success
  end

  test "logs why a check failed" do
    use_checks(check("Cache works") { raise "SlowDown: please reduce your request rate" })
    log = capture_log { get "/healthcheck", headers: { "Accept" => "application/json" } }

    assert_response :service_unavailable
    assert_match(/Health check failed: Cache works: Error: SlowDown: please reduce your request rate \(\d+(\.\d+)? ms\)/, log)
  end

  test "checks migrations without re-pointing the shared connection pool" do
    use_checks(original_check("Database migrations are up to date"))
    ActiveRecord::Base.connection_handler.expects(:establish_connection).never

    get "/healthcheck", headers: { "Accept" => "application/json" }

    assert_response :success
    assert_equal "No pending migrations", response.parsed_body["checks"].first["message"]
  end

  test "a storage probe that times out does not hold the request for its cleanup" do
    use_checks(original_check(STORAGE_CHECK).merge(timeout: 0.2))
    ActiveStorage::Blob.service.stubs(:upload).with { sleep 1 }
    ActiveStorage::Blob.service.stubs(:delete).with { sleep 5 }

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    get "/healthcheck", headers: { "Accept" => "application/json" }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_response :service_unavailable
    assert_operator elapsed, :<, 2
  end

  test "the storage probe has no run limit that would cache one failure for an hour" do
    assert_nil original_check(STORAGE_CHECK)[:rate]
  end

  private

  def original_check(name)
    @original_checks.find { it[:name] == name }
  end

  def check(name, &block)
    { name:, block:, timeout: 10, options: {}, status: :active }
  end

  def use_checks(*checks)
    @checks.replace(checks)
  end

  def capture_log
    output = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(output)
    yield
    output.string
  ensure
    Rails.logger = original_logger
  end
end
