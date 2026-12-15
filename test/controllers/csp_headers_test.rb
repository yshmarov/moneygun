# frozen_string_literal: true

require "test_helper"

class CspHeadersTest < ActionDispatch::IntegrationTest
  test "public pages emit an enforced policy" do
    get new_session_url

    assert_response :success
    policy = response.headers["Content-Security-Policy"]
    assert_predicate policy, :present?
    assert_match "base-uri 'self'", policy
    assert_match "frame-ancestors 'self'", policy
    assert_match %r{form-action[^;]*https://checkout\.stripe\.com}, policy
    assert_match %r{form-action[^;]*https://billing\.stripe\.com}, policy
  end

  test "authenticated pages emit an enforced policy" do
    sign_in users(:one)

    get organizations_url

    assert_response :success
    assert_predicate response.headers["Content-Security-Policy"], :present?
  end

  test "a sampled page load reports Trusted Types violations without enforcing them" do
    get new_session_url

    assert_match "require-trusted-types-for 'script'", response.headers["Content-Security-Policy-Report-Only"]
    assert_no_match "trusted-types", response.headers["Content-Security-Policy"]
  end

  test "pages do not hand the script nonce to Turbo" do
    get new_session_url

    assert_select "meta[name=csp-nonce]", count: 0
  end

  test "a no-store page opts out of Turbo's cache" do
    sign_in users(:one)

    get organization_dashboard_url(organizations(:one))

    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end
end
