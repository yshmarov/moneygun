# frozen_string_literal: true

require "test_helper"

class AllgoodHealthCheckTest < ActionDispatch::IntegrationTest
  test "an admin can open the health check page served by the mounted engine" do
    sign_in_as_admin users(:one)

    get "/healthcheck", headers: { "Accept" => "application/json" }

    assert_includes [ 200, 503 ], response.status
    assert_predicate response.parsed_body["checks"], :present?
  end
end
