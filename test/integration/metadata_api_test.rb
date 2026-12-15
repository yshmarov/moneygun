# frozen_string_literal: true

require "test_helper"

class MetadataApiTest < ActionDispatch::IntegrationTest
  FIELDS = %w[id organization_id name description status priority category is_active start_date due_date completion_percentage tags created_at updated_at url web_url].sort.freeze

  setup do
    @organization = organizations(:one)
    @project = project_management_projects(:one)
    @user = users(:one)
    @token = @user.access_tokens.create!(name: "Integration", scopes: %w[projects:read members:read audit_log:read])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "successful reads are separate from identified refusals" do
    get organization_project_management_project_path(@organization, @project, format: :json), headers: @headers

    assert_response :success
    assert_predicate @token.reload, :last_successful_at?
    assert_nil @token.last_refused_at
    successful_at = @token.last_successful_at
    travel 2.minutes do
      get organization_project_management_project_path(organizations(:two), @project, format: :json), headers: @headers

      assert_response :not_found
      assert_equal successful_at, @token.reload.last_successful_at
      assert_equal "not_found", @token.last_refusal_code
    end
  end

  test "project representations contain only the explicit scalar allowlist" do
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :success
    assert_equal 1, response.parsed_body["data"].size
    assert_nil response.parsed_body["next_cursor"]
    response.parsed_body["data"].each { assert_equal FIELDS, it.keys.sort }
    get organization_project_management_project_path(@organization, @project, format: :json), headers: @headers

    assert_equal FIELDS, response.parsed_body.keys.sort
    assert_equal @project.to_param, response.parsed_body["id"]
    assert_equal organization_project_management_project_url(@organization, @project), response.parsed_body["web_url"]
    assert_equal 2, AuditLog.where(action: "integration.metadata_read", actor_kind: "api").count
    %w[secret_token budget price cost contact_email phone_number].each { assert_not_includes response.body, it }
  end

  test "an unchanged read returns 304 against its weak ETag, and a change produces a new ETag" do
    url = organization_project_management_project_path(@organization, @project, format: :json)
    get url, headers: @headers
    etag = response.headers.fetch("ETag")

    assert_match(%r{\AW/"}, etag)
    get url, headers: @headers.merge("If-None-Match" => etag)

    assert_response :not_modified
    assert_empty response.body
    @project.update!(name: "Renamed")
    get url, headers: @headers.merge("If-None-Match" => etag)

    assert_response :success
    assert_not_equal etag, response.headers["ETag"]
  end

  test "required agreements deny reads without a login redirect" do
    Agreements.stubs(:pending_version).with("organization_dpa", subject: @organization).returns(Object.new)
    Agreements.stubs(:pending_version).with("user_terms", subject: @user).returns(nil)
    get organization_project_management_project_path(@organization, @project, format: :json), headers: @headers

    assert_response :forbidden
    assert_equal "agreement_required", response.parsed_body.dig("error", "code")
  end

  test "malformed parameters return a controlled error and our own bugs stay server errors" do
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers, params: { cursor: ["x"] }

    assert_response :bad_request
    get organization_project_management_projects_path(@organization, format: :json, limit: "ten"), headers: @headers

    assert_response :bad_request
    get organization_project_management_projects_path(@organization, format: :json, status: "planning"), headers: @headers

    assert_response :bad_request
    ProjectManagement::ProjectRepresentation.stubs(:call).raises(ArgumentError)

    assert_raises(ArgumentError) { get organization_project_management_project_path(@organization, @project, format: :json), headers: @headers }
  end

  test "policy applies: a non-admin member cannot read projects" do
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    token = users(:unassociated).access_tokens.create!(name: "Member", scopes: %w[projects:read])
    get organization_project_management_projects_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{token.token}" }

    assert_response :forbidden
    assert_equal "forbidden", response.parsed_body.dig("error", "code")
  end

  test "cross tenant access is denied" do
    get organization_project_management_projects_path(organizations(:two), format: :json), headers: @headers

    assert_response :not_found
    get organization_project_management_project_path(@organization, project_management_projects(:two), format: :json), headers: @headers

    assert_response :not_found
  end

  test "each action requires its scope and names the missing one" do
    token = @user.access_tokens.create!(name: "Members only", scopes: %w[members:read])
    headers = { "Authorization" => "Bearer #{token.token}" }
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
    assert_includes response.headers["WWW-Authenticate"], 'error="insufficient_scope", scope="projects:read"'
    assert_equal "insufficient_scope", token.reload.last_refusal_code
    get organization_memberships_path(@organization, format: :json), headers: headers

    assert_response :success
  end

  test "only declared JSON actions are reachable with a token, even alongside a session" do
    sign_in @user
    get organization_project_management_project_path(@organization, @project), headers: @headers

    assert_response :not_found
    get new_organization_project_management_project_path(@organization, format: :json), headers: @headers

    assert_response :not_found
    get edit_organization_project_management_project_path(@organization, @project, format: :json), headers: @headers

    assert_response :not_found
    put organization_project_management_project_path(@organization, @project, format: :json), params: { project: { name: "X" } }, headers: @headers, as: :json

    assert_response :not_found
    get organization_dashboard_path(@organization, format: :json), headers: @headers

    assert_response :not_found
  end

  test "pagination is signed and bound to its context" do
    @organization.project_management_projects.create!(name: "Second", membership: memberships(:one))
    get organization_project_management_projects_path(@organization, format: :json, limit: 1), headers: @headers

    assert_response :success
    first_id = response.parsed_body["data"].sole["id"]
    next_url = response.headers.fetch("Link")[/<([^>]+)>/, 1]

    assert_includes next_url, "cursor=#{CGI.escape(response.parsed_body.fetch('next_cursor'))}"
    get next_url, headers: @headers

    assert_response :success
    assert_not_equal first_id, response.parsed_body["data"].sole["id"]
    assert_nil response.parsed_body["next_cursor"]
    get "#{next_url}&status=x", headers: @headers

    assert_response :bad_request
    get organization_project_management_projects_path(@organization, format: :json, cursor: "tampered"), headers: @headers

    assert_response :bad_request
    get organization_project_management_projects_path(@organization, format: :json, limit: 101), headers: @headers

    assert_response :bad_request
  end

  test "membership deactivation and a block take effect on the next request" do
    membership = @organization.memberships.create!(user: users(:unassociated), role: "admin")
    token = users(:unassociated).access_tokens.create!(name: "Member", scopes: %w[projects:read])
    headers = { "Authorization" => "Bearer #{token.token}" }
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :success
    membership.update!(deactivated_at: Time.current)
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :not_found
    membership.update!(deactivated_at: nil)
    Flipper.enable(:integrations_blocked, @organization)
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :not_found
  end

  test "a soft-deleted organization refuses both token types" do
    org_token = @organization.access_tokens.create!(name: "Automation", scopes: %w[projects:read])
    @organization.update!(deleted_at: Time.current)
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :not_found
    get organization_project_management_projects_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{org_token.token}" }

    assert_response :unauthorized
  end

  test "the audit trail lists who did what without metadata, and holds entries back a minute" do
    travel_to(2.minutes.ago) do
      AuditLog.log!(organization: @organization, subject: @project, actor: memberships(:one), action: "project.created", actor_kind: "member", metadata: { ip_address: "203.0.113.9" })
    end
    fresh = AuditLog.log!(organization: @organization, action: "organization.updated", actor_kind: "system")
    get organization_audit_logs_path(@organization, format: :json), headers: @headers

    assert_response :success
    entries = response.parsed_body["data"]
    created = entries.find { it["action"] == "project.created" }

    assert_equal({ "type" => "project", "id" => AuditLog.encode_id(@project.id) }, created["subject"])
    assert_equal memberships(:one).to_param, created.dig("actor", "membership_id")
    assert_not_includes response.body, "203.0.113.9"
    assert_not_includes entries.pluck("id"), fresh.to_param
    assert_difference -> { @organization.audit_logs.where(action: "integration.metadata_read").count }, 1 do
      get organization_audit_logs_path(@organization, format: :json, created_after: 1.day.ago.utc.iso8601), headers: @headers
    end
    get organization_audit_logs_path(@organization, format: :json, created_after: "yesterday"), headers: @headers

    assert_response :bad_request
  end

  test "members list includes deactivated members for administrators" do
    deactivated = @organization.memberships.create!(user: users(:unassociated), role: "member", deactivated_at: Time.current)
    get organization_memberships_path(@organization, format: :json), headers: @headers

    member = response.parsed_body["data"].find { it["id"] == deactivated.to_param }

    assert_equal({ "role" => "member", "active" => false, "email" => users(:unassociated).email }, member.slice("role", "active", "email"))
    @organization.memberships.create!(user: users(:three), role: "member")
    token = users(:three).access_tokens.create!(name: "Member", scopes: %w[members:read])
    get organization_memberships_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{token.token}" }

    assert(response.parsed_body["data"].all? { it["active"] })
  end
end
