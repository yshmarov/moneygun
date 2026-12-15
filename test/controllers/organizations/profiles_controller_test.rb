# frozen_string_literal: true

require "test_helper"

class Organizations::ProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @token = @organization.access_tokens.create!(name: "Admin automation", scopes: %w[organizations:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "renaming needs organizations:write, and an administrator behind a personal token" do
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Renamed by API" } }, headers: @headers, as: :json

    assert_response :success
    assert_equal "Renamed by API", @organization.reload.name
    log = @organization.audit_logs.find_by!(action: "organization.updated")

    assert_equal [@token, "api"], [log.actor, log.actor_kind]
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    token = users(:unassociated).access_tokens.create!(name: "Personal", scopes: %w[organizations:write])
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Denied" } }, headers: { "Authorization" => "Bearer #{token.token}" }, as: :json

    assert_response :forbidden
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "" } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal ["name"], response.parsed_body.dig("error", "fields")
  end

  test "unknown attributes and the browser are refused" do
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "X", privacy_setting: "public" } }, headers: @headers, as: :json

    assert_response :bad_request
  end

  test "the browser is refused" do
    sign_in users(:one)
    patch organization_profile_path(@organization), params: { organization: { name: "X" } }

    assert_response :not_acceptable
  end
end
