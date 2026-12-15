# frozen_string_literal: true

require "test_helper"

class Organizations::AssistantAccessesControllerTest < ActionDispatch::IntegrationTest
  READ = %w[projects:read members:read].freeze

  setup do
    @organization = organizations(:one)
    @member = users(:two)
    @organization.memberships.create!(user: @member, role: "member")
    sign_in users(:one)
  end

  test "turning assistants off cuts every connection out of the organization and refuses new ones" do
    here_only = connect(users(:one), [@organization])
    also_elsewhere = connect(@member, [@organization, organizations(:two)])
    delete organization_assistant_access_path(@organization)

    assert_redirected_to organization_connected_apps_path(@organization)
    assert_not_predicate @organization.reload, :assistants_allowed?
    assert_predicate here_only.reload, :revoked_at?
    assert_equal [organizations(:two)], also_elsewhere.reload.organizations
    changes = @organization.audit_logs.where(action: "organization.updated").map { it.metadata["changes"]["assistants_allowed"] }

    assert_equal [[true, false]], changes
    assert_raises(ActiveRecord::RecordInvalid) { connect(@member, [@organization]) }

    get organization_connected_apps_path(@organization)

    assert_response :success
    assert_select "form[action=?] button[aria-checked=false]", organization_assistant_access_path(@organization)
    assert_select "code", text: Mcp.resource, count: 0
  end

  test "turning assistants on again lets members connect, without reviving old connections" do
    connection = connect(@member, [@organization])
    delete organization_assistant_access_path(@organization)
    post organization_assistant_access_path(@organization)

    assert_predicate @organization.reload, :assistants_allowed?
    assert_predicate connection.reload, :revoked_at?
    assert connect(@member, [@organization]).reaches?(@organization)
  end

  test "a member who is not an admin cannot change it" do
    sign_in @member
    delete organization_assistant_access_path(@organization)

    assert_predicate @organization.reload, :assistants_allowed?
  end

  test "an administrator can turn assistants off during a platform pause" do
    connection = connect(@member, [@organization])
    Flipper.enable(:mcp_paused)
    delete organization_assistant_access_path(@organization)

    assert_redirected_to organization_connected_apps_path(@organization)
    assert_not_predicate @organization.reload, :assistants_allowed?
    assert_predicate connection.reload, :revoked_at?
    Flipper.disable(:mcp_paused)

    assert_not Mcp.enabled?(@organization)
  end

  test "an administrator can turn assistants on without lifting a platform pause" do
    @organization.forbid_assistants!
    Flipper.enable(:mcp_paused)
    post organization_assistant_access_path(@organization)

    assert_redirected_to organization_connected_apps_path(@organization)
    assert_predicate @organization.reload, :assistants_allowed?
    assert_not Mcp.enabled?(@organization)
  end

  private

  def connect(user, organizations)
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
    Oauth::Connection.authorize!(user:, application:, scopes: READ, organizations:)
  end
end
