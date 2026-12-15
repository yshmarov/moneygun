# frozen_string_literal: true

require "test_helper"

class OrganizationApiTokenTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @token = @organization.access_tokens.create!(name: "Automation", scopes: %w[projects:read members:read members:write organizations:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "reads every project in its organization, as an administrator's view does" do
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :success
    assert_equal @organization.project_management_projects.count, response.parsed_body["data"].size
    get organization_project_management_project_path(@organization, project_management_projects(:one), format: :json), headers: @headers

    assert_response :success
  end

  test "is confined to its organization and its scopes" do
    get organization_project_management_projects_path(organizations(:two), format: :json), headers: @headers

    assert_response :not_found
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Denied" } }, headers: @headers, as: :json

    assert_response :forbidden
    post organizations_path(format: :json), params: { organization: { name: "Denied" } }, headers: @headers, as: :json

    assert_response :forbidden
    get organization_audit_logs_path(@organization, format: :json), headers: @headers

    assert_response :forbidden
  end

  test "invites and renames with its own scopes and is the audited actor" do
    post organization_invitations_path(@organization, format: :json), params: { invitation: { email: "bot-invite@example.test", role: "member" } }, headers: @headers, as: :json

    assert_response :created
    log = @organization.audit_logs.where(action: "invitation.created").order(:id).last

    assert_equal @token, log.actor
    assert_equal "api", log.actor_kind
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Renamed by key" } }, headers: @headers, as: :json

    assert_response :success
    assert_equal "Renamed by key", @organization.reload.name
  end

  test "stops at a block and at deletion" do
    Flipper.enable(:integrations_blocked, @organization)
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :not_found
    Flipper.disable(:integrations_blocked)
    @organization.update!(deleted_at: Time.current)
    travel 2.minutes do
      get organization_project_management_projects_path(@organization, format: :json), headers: @headers

      assert_response :unauthorized
      assert_equal "unavailable", @token.reload.last_refusal_code
    end
  end
end
