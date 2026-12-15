# frozen_string_literal: true

require "test_helper"

class IdentitiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @token = @user.access_tokens.create!(name: "Integration", scopes: %w[projects:read members:read])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "identity names the calling token and reports its previous use, not this request" do
    get identity_path(format: :json), headers: @headers

    assert_response :success
    assert_equal ["personal", "Integration", @token.token_last_four], response.parsed_body.values_at("type", "name", "last_four")
    assert_nil response.parsed_body["last_used_at"]
    organization = response.parsed_body["organizations"].sole

    assert_equal [organizations(:one).to_param, organizations(:one).name], organization.values_at("id", "name")
    assert_equal organization_project_management_projects_url(organizations(:one), format: :json), organization["projects_url"]
    first_use = @token.reload.last_used_at
    travel 2.minutes do
      get identity_path(format: :json), headers: @headers

      assert_equal first_use.utc.iso8601, response.parsed_body["last_used_at"]
    end
  end

  test "an organization token sees only its organization" do
    token = organizations(:one).access_tokens.create!(name: "Automation", scopes: %w[projects:read])
    get identity_path(format: :json), headers: { "Authorization" => "Bearer #{token.token}" }

    assert_response :success
    assert_equal "organization", response.parsed_body["type"]
    assert_equal [organizations(:one).to_param], response.parsed_body["organizations"].pluck("id")
  end

  test "a request without a token is refused, and a session cookie is not a substitute" do
    sign_in @user
    get identity_path(format: :json)

    assert_response :unauthorized
    assert_equal "invalid_token", response.parsed_body.dig("error", "code")
    assert_includes response.headers["WWW-Authenticate"], "Bearer"
  end

  test "tokens never receive a session cookie or a cached response" do
    get identity_path(format: :json), headers: @headers

    assert_nil response.headers["Set-Cookie"]
    assert_includes response.headers["Cache-Control"], "no-store"
  end

  test "a blocked organization disappears and a pause answers 503 with Retry-After" do
    Flipper.enable(:integrations_blocked, organizations(:one))
    get identity_path(format: :json), headers: @headers

    assert_response :not_found
    Flipper.disable(:integrations_blocked)
    Flipper.enable(:integrations_paused)
    get identity_path(format: :json), headers: @headers

    assert_response :service_unavailable
    assert_equal Integrations::RETRY_AFTER, response.headers["Retry-After"]
    assert_equal "temporarily_unavailable", response.parsed_body.dig("error", "code")
  end

  test "unknown credentials leave no trace, and an identified refusal is recorded" do
    attributes = @token.attributes
    get identity_path(format: :json), headers: { "Authorization" => "Bearer mg_pat_#{'x' * 43}" }

    assert_response :unauthorized
    assert_equal attributes, @token.reload.attributes
    @token.revoke!
    travel 2.minutes do
      get identity_path(format: :json), headers: @headers

      assert_response :unauthorized
      assert_equal "revoked", @token.reload.last_refusal_code
    end
  end

  test "agreements, banned owners and malformed queries are refused with their own codes" do
    User.any_instance.stubs(:terms_accepted?).returns(false)
    get identity_path(format: :json), headers: @headers

    assert_response :forbidden
    assert_equal "agreement_required", response.parsed_body.dig("error", "code")
    User.any_instance.unstub(:terms_accepted?)
    get identity_path(format: :json, limit: "ten"), headers: @headers

    assert_response :bad_request
    get identity_path(format: :json), headers: @headers, params: { cursor: ["a"] }

    assert_response :bad_request
    @user.ban!
    get identity_path(format: :json), headers: @headers

    assert_response :unauthorized
  end

  test "rate limits answer 429 with Retry-After" do
    Rails.cache.stubs(:increment).returns(121)
    get identity_path(format: :json), headers: @headers

    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end
end
