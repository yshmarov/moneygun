# frozen_string_literal: true

require "test_helper"

class IdempotencyTest < ActionDispatch::IntegrationTest
  setup do
    @token = users(:one).access_tokens.create!(name: "Setup", scopes: User::AccessToken::SCOPES)
    @headers = { "Authorization" => "Bearer #{@token.token}", "Idempotency-Key" => "create-1" }
  end

  test "a retried POST replays the first response instead of acting twice" do
    assert_difference "Organization.count", 1 do
      2.times { post organizations_path(format: :json), params: { organization: { name: "Once" } }, headers: @headers, as: :json }
    end
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal Organization.find_by!(name: "Once").to_param, response.parsed_body["id"]
  end

  test "reusing a key for a different request is refused" do
    post organizations_path(format: :json), params: { organization: { name: "First" } }, headers: @headers, as: :json
    assert_no_difference "Organization.count" do
      post organizations_path(format: :json), params: { organization: { name: "Second" } }, headers: @headers, as: :json
    end

    assert_response :conflict
    assert_equal "idempotency_key_reused", response.parsed_body.dig("error", "code")
  end

  test "validation errors replay but other refusals release the key" do
    2.times { post organizations_path(format: :json), params: { organization: { name: "" } }, headers: @headers, as: :json }

    assert_response :unprocessable_content
    assert_equal "true", response.headers["Idempotent-Replayed"]
    headers = @headers.merge("Idempotency-Key" => "after-activation")
    Flipper.enable(:integrations_blocked, organizations(:one))
    post organizations_path(format: :json), params: { organization: { name: "Later" } }, headers: headers, as: :json

    assert_response :not_found
    Flipper.disable(:integrations_blocked)
    post organizations_path(format: :json), params: { organization: { name: "Later" } }, headers: headers, as: :json

    assert_response :created
    assert_nil response.headers["Idempotent-Replayed"]
  end

  test "a replay is refused once the organization is blocked" do
    path = organization_invitations_path(organizations(:one), format: :json)
    params = { invitation: { email: "replayed@example.test", role: "member" } }
    post path, params:, headers: @headers, as: :json

    assert_response :created
    Flipper.enable(:integrations_blocked, organizations(:one))
    post path, params:, headers: @headers, as: :json

    assert_response :not_found
    assert_nil response.headers["Idempotent-Replayed"]
  end

  test "a key held by an unfinished request is refused until its lease lapses" do
    Integrations::IdempotencyKey.create!(credential: @token.reference, key: "create-1",
                                         request_digest: Digest::SHA256.hexdigest(["POST", "/organizations.json", { organization: { name: "Held" } }.to_json].join("\n")))
    post organizations_path(format: :json), params: { organization: { name: "Held" } }, headers: @headers, as: :json

    assert_response :conflict
    assert_equal "idempotency_key_in_progress", response.parsed_body.dig("error", "code")
    travel 2.minutes do
      post organizations_path(format: :json), params: { organization: { name: "Held" } }, headers: @headers, as: :json

      assert_response :created
    end
  end

  test "keys are scoped to the token, malformed keys are refused and old keys expire" do
    other = users(:one).access_tokens.create!(name: "Other", scopes: User::AccessToken::SCOPES)
    post organizations_path(format: :json), params: { organization: { name: "A" } }, headers: @headers, as: :json
    assert_difference "Organization.count", 1 do
      post organizations_path(format: :json), params: { organization: { name: "A" } }, headers: @headers.merge("Authorization" => "Bearer #{other.token}"), as: :json
    end
    post organizations_path(format: :json), params: { organization: { name: "B" } }, headers: @headers.merge("Idempotency-Key" => "spaces are not allowed"), as: :json

    assert_response :bad_request
    travel 25.hours do
      Integrations::UpkeepJob.perform_now

      assert_empty Integrations::IdempotencyKey.all
    end
  end
end
