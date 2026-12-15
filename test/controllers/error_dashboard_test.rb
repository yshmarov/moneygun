# frozen_string_literal: true

require "test_helper"

class ErrorDashboardTest < ActionDispatch::IntegrationTest
  setup { Rails.error.report(RuntimeError.new("page failed"), handled: true) }

  test "an administrator can read and resolve a recorded error" do
    error = SolidErrors::Error.last
    sign_in_as_admin users(:one)
    get "/errors"

    assert_response :success
    assert_includes response.body, "page failed"
    get "/errors/#{error.id}"

    assert_response :success
    patch "/errors/#{error.id}", params: { error: { resolved_at: Time.current } }

    assert_predicate error.reload, :resolved?
  end

  test "its inline scripts carry the nonce the content security policy asks for" do
    sign_in_as_admin users(:one)
    get "/errors"
    nonce = response.headers["Content-Security-Policy"][/'nonce-([^']+)'/, 1]

    assert_predicate nonce, :present?
    assert_select("script") { |scripts| scripts.each { assert_equal nonce, it["nonce"] } }
  end

  test "nobody else finds it" do
    get "/errors"

    assert_response :not_found
    sign_in users(:two)
    get "/errors"

    assert_response :not_found
  end
end
