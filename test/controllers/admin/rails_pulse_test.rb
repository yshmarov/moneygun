# frozen_string_literal: true

require "test_helper"

class Admin::RailsPulseTest < ActionDispatch::IntegrationTest
  test "admin opens the performance dashboard" do
    sign_in_as_admin

    get "/pulse"

    assert_response :success
  end

  test "admin without two-factor authentication cannot reach the dashboard" do
    sign_in users(:one)

    get "/pulse"

    assert_response :not_found
  end

  test "non-admin user cannot reach the dashboard" do
    sign_in users(:two)

    get "/pulse"

    assert_response :not_found
  end

  test "a visit is recorded by route, without its values" do
    RailsPulse.configuration.enabled = true
    sign_in users(:one)

    assert_difference -> { RailsPulse::Request.count }, 1 do
      get organization_path(organizations(:one)), params: { filter: "private-value" }, headers: { "X-Request-Id" => "private-value" }
    end

    recorded = RailsPulse::Request.last

    assert_equal organization_path(":id"), recorded.route.path
    assert_not_equal "private-value", recorded.request_uuid
    assert recorded.operations.exists?(operation_type: "sql")
    assert_empty recorded.operations.where.not(actual_sql: nil)
  ensure
    RailsPulse.configuration.enabled = false
  end

  test "engine pages are recorded under their mount path" do
    sign_in_as_admin
    RailsPulse.configuration.enabled = true

    get "/jobs/jobs"

    assert_equal "/jobs/jobs", RailsPulse::Request.last.route.path
  ensure
    RailsPulse.configuration.enabled = false
  end

  test "app pages keep their path when an engine passed on the request first" do
    RailsPulse.configuration.enabled = true

    get "/scim/v2/Users"

    assert_equal "/scim/v2/Users", RailsPulse::Request.last.route.path
  ensure
    RailsPulse.configuration.enabled = false
  end

  test "a missing page inside an engine does not ask for a route backfill" do
    RailsPulse.configuration.enabled = true

    sign_in_as_admin
    get "/jobs/missing"

    assert_response :not_found
    assert_equal "/:unmatched", RailsPulse::Request.last.route.path
    assert_not_predicate RailsPulse::Route, :needs_action_backfill?
  ensure
    RailsPulse.configuration.enabled = false
  end

  test "unmatched paths and operation keys stay out of request details" do
    RailsPulse.configuration.enabled = true
    app = lambda do |_env|
      Rails.cache.read("private-key")
      ApplicationRecord.connection.select_value("SELECT 'private-key'")
      ActiveSupport::Notifications.instrument("request.net_http", method: "GET", uri: "https://example.org/private-key")
      [404, {}, []]
    end

    Rack::MockRequest.new(RailsPulse::Middleware::RequestCollector.new(app)).get("/private-key")

    recorded = RailsPulse::Request.last

    assert_equal "/:unmatched", recorded.route.path
    assert_equal "SELECT ?", recorded.operations.find_by!(operation_type: "sql").query.normalized_sql
    assert_equal %w[cache_read http], recorded.operations.where(operation_type: %w[cache_read http]).order(:operation_type).pluck(:label)
  ensure
    RailsPulse.configuration.enabled = false
  end
end
