# frozen_string_literal: true

require "test_helper"

class AdministrationApiTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @project = project_management_projects(:one)
    @token = @organization.access_tokens.create!(name: "Admin automation", scopes: %w[audit_log:read members:read members:write organizations:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "the audit trail lists who did what, without metadata" do
    travel_to(2.minutes.ago) do
      AuditLog.log!(organization: @organization, subject: @project, actor: memberships(:one), action: "project.updated", actor_kind: "member", metadata: { ip_address: "203.0.113.9" })
    end
    get organization_audit_logs_path(@organization, format: :json), headers: @headers

    assert_response :success
    viewed = response.parsed_body["data"].find { it["action"] == "project.updated" }

    assert_equal({ "type" => "project", "id" => AuditLog.encode_id(@project.id) }, viewed["subject"])
    assert_equal memberships(:one).to_param, viewed.dig("actor", "membership_id")
    assert_not_includes response.body, "203.0.113.9"
  end

  test "the audit trail holds back entries until they are a minute old, so a resuming collector cannot skip one" do
    fresh = AuditLog.log!(organization: @organization, action: "organization.updated", actor_kind: "system")
    get organization_audit_logs_path(@organization, format: :json), headers: @headers

    assert_not_includes response.parsed_body["data"].pluck("id"), fresh.to_param
    travel 2.minutes do
      get organization_audit_logs_path(@organization, format: :json), headers: @headers

      assert_includes response.parsed_body["data"].pluck("id"), fresh.to_param
    end
  end

  test "created_after resumes the audit trail and reading it is itself audited once" do
    old = travel_to(2.days.ago) { AuditLog.log!(organization: @organization, action: "organization.updated", actor_kind: "system") }
    recent = travel_to(2.minutes.ago) { AuditLog.log!(organization: @organization, action: "organization.updated", actor_kind: "system") }
    assert_difference -> { @organization.audit_logs.where(action: "integration.metadata_read").count }, 1 do
      get organization_audit_logs_path(@organization, format: :json, created_after: 1.day.ago.utc.iso8601), headers: @headers
    end

    ids = response.parsed_body["data"].pluck("id")

    assert_includes ids, recent.to_param
    assert_not_includes ids, old.to_param
  end

  test "a personal token reads the audit trail only where its user is an administrator or viewer" do
    membership = @organization.memberships.create!(user: users(:unassociated), role: "member")
    token = users(:unassociated).access_tokens.create!(name: "Personal", scopes: %w[audit_log:read members:read])
    headers = { "Authorization" => "Bearer #{token.token}" }
    get organization_audit_logs_path(@organization, format: :json), headers: headers

    assert_response :forbidden
    get organization_memberships_path(@organization, format: :json), headers: headers

    assert_response :success
    assert(response.parsed_body["data"].all? { it["active"] })
    membership.update!(role: "viewer")
    get organization_audit_logs_path(@organization, format: :json), headers: headers

    assert_response :success
  end

  test "members list includes deactivated members for an organization token" do
    deactivated = @organization.memberships.create!(user: users(:unassociated), role: "member", deactivated_at: Time.current)
    get organization_memberships_path(@organization, format: :json), headers: @headers

    assert_response :success
    member = response.parsed_body["data"].find { it["id"] == deactivated.to_param }

    assert_equal({ "role" => "member", "active" => false, "email" => users(:unassociated).email }, member.slice("role", "active", "email"))
  end

  test "an organization token invites, lists, resends and revokes, and is the audited inviter" do
    assert_enqueued_emails 1 do
      post organization_invitations_path(@organization, format: :json), params: { invitation: { email: "new.teammate@example.test", role: "member" } }, headers: @headers, as: :json
    end

    assert_response :created
    invitation = @organization.invitations.find_by!(email: "new.teammate@example.test")

    assert_not_includes response.body, invitation.token
    assert @organization.audit_logs.exists?(action: "invitation.created", actor: @token, actor_kind: "api")
    get organization_invitations_path(@organization, format: :json), headers: @headers

    assert_includes response.parsed_body["data"].pluck("id"), Invitation.encode_id(invitation.id)
    post resend_organization_invitation_path(@organization, Invitation.encode_id(invitation.id), format: :json), headers: @headers

    assert_response :too_many_requests
    delete organization_invitation_path(@organization, Invitation.encode_id(invitation.id), format: :json), headers: @headers

    assert_response :no_content
    assert_not Invitation.exists?(invitation.id)
    post organization_invitations_path(@organization, format: :json), params: { invitation: { email: "not-an-email", role: "member" } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal ["email"], response.parsed_body.dig("error", "fields")
  end

  test "invitation pages follow on, and cursors carry no acceptance token" do
    invitations = %w[first second].map { @organization.invitations.create!(email: "#{it}@example.test", role: "member", invited_by: users(:one)) }
    ids = []
    url = organization_invitations_path(@organization, format: :json, limit: 1)
    while url
      flunk "pagination did not end" if ids.size > invitations.size + 5
      get url, headers: @headers

      assert_response :success
      cursor = Base64.decode64(response.parsed_body["next_cursor"].to_s.split("--").first.to_s)
      @organization.invitations.pluck(:token).each { assert_not_includes cursor, it }
      ids.concat(response.parsed_body["data"].pluck("id"))
      url = response.headers["Link"]&.slice(/<([^>]+)>/, 1)
    end

    assert_equal @organization.invitations.pending.order(:id).map { Invitation.encode_id(it.id) }.sort, ids.sort
  end

  test "renaming needs organizations:write and an administrator behind a personal token" do
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Renamed by API" } }, headers: @headers, as: :json

    assert_response :success
    assert_equal "Renamed by API", @organization.reload.name
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    token = users(:unassociated).access_tokens.create!(name: "Personal", scopes: %w[organizations:write])
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Denied" } }, headers: { "Authorization" => "Bearer #{token.token}" }, as: :json

    assert_response :forbidden
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "" } }, headers: @headers, as: :json

    assert_response :unprocessable_content
  end
end
