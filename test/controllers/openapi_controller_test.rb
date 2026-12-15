# frozen_string_literal: true

require "test_helper"

class OpenapiControllerTest < ActionDispatch::IntegrationTest
  test "anyone can read the API contract, and a deploy replaces it within minutes" do
    get openapi_path(format: :json)

    assert_response :success
    assert_equal "/openapi.json", openapi_path(format: :json)
    assert_equal "3.1", response.parsed_body["openapi"].first(3)
    assert_equal "max-age=300, public", response.headers["Cache-Control"]
    assert_nil response.headers["Set-Cookie"]
  end
end
