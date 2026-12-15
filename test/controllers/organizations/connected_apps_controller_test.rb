# frozen_string_literal: true

require "test_helper"

class Organizations::ConnectedAppsControllerTest < ActionDispatch::IntegrationTest
  READ = %w[projects:read members:read].freeze

  setup do
    @organization = organizations(:one)
    @member = users(:two)
    @membership = @organization.memberships.create!(user: @member, role: "member", display_name: "Directory Name")
    organizations(:three).memberships.create!(user: users(:three), role: "member")
    sign_in users(:one)
  end

  test "an administrator sees every live connection that reaches the organization" do
    connection = connect(@member, [@organization, organizations(:two)], name: "Member assistant")
    connect(users(:one), [@organization], name: "Administrator assistant")
    connect(users(:three), [organizations(:three)], name: "Elsewhere assistant")
    get organization_connected_apps_path(@organization)

    assert_response :success
    assert_select "code", text: Mcp.resource
    assert_select "li", text: /Member assistant/ do
      assert_select "p", text: I18n.t("connected_apps.address", hosts: "assistant.example")
      assert_select "p", text: I18n.t("organizations.connected_apps.index.connected_by", person: "Directory Name · #{@member.email}")
      assert_select "li", text: I18n.t("integrations.scopes.projects_read")
      assert_select "time[datetime=?]", connection.authorized_at.iso8601
      assert_select "form[action=?]", organization_connected_app_path(@organization, connection)
    end
    assert_includes response.body, "Administrator assistant"
    assert_not_includes response.body, "Elsewhere assistant"
    assert_not_includes response.body, organizations(:two).name
  end

  test "removing the organization leaves the person's other organizations connected" do
    connection = connect(@member, [@organization, organizations(:two)])
    delete organization_connected_app_path(@organization, connection)

    assert_redirected_to organization_connected_apps_path(@organization)
    assert_not connection.reload.revoked_at?
    assert_equal [organizations(:two)], connection.organizations
    assert_equal [memberships(:one)], @organization.audit_logs.where(action: "integration.connection_organization_removed").map(&:actor)
    assert_empty organizations(:two).audit_logs.where(action: "integration.connection_revoked")
  end

  test "a connection that does not reach the organization is not found" do
    connection = connect(@member, [organizations(:two)])
    delete organization_connected_app_path(@organization, connection)

    assert_response :not_found
    assert_equal [organizations(:two)], connection.reload.organizations
  end

  test "ordinary members can neither see nor remove connections" do
    connection = connect(@member, [@organization])
    sign_in @member
    get edit_organization_path(@organization)

    assert_select "a[href=?]", organization_connected_apps_path(@organization), count: 0
    get organization_connected_apps_path(@organization)

    assert_response :not_found
    delete organization_connected_app_path(@organization, connection)

    assert_response :not_found
    assert_equal [@organization], connection.reload.organizations
  end

  test "administrators can reach the policy setting during a pause even without connections" do
    Flipper.enable(:mcp_paused)
    get edit_organization_path(@organization)

    assert_select "a[href=?]", organization_connected_apps_path(@organization)
    get organization_connected_apps_path(@organization)

    assert_response :success
    assert_select "form[action=?] button[aria-checked=true]", organization_assistant_access_path(@organization)
    assert_select "code", text: Mcp.resource, count: 0
  end

  test "while paused a live connection is still listed and can be removed" do
    connection = connect(@member, [@organization])
    Flipper.enable(:mcp_paused)
    get edit_organization_path(@organization)

    assert_select "a[href=?]", organization_connected_apps_path(@organization)
    get organization_connected_apps_path(@organization)

    assert_response :success
    assert_select "code", text: Mcp.resource, count: 0
    delete organization_connected_app_path(@organization, connection)

    assert_redirected_to organization_connected_apps_path(@organization)
    assert_predicate connection.reload, :revoked_at?
  end

  private

  def connect(user, organizations, name: "Assistant")
    application = Oauth::Application.create!(name:, redirect_uri: "https://assistant.example/callback", confidential: false)
    Oauth::Connection.authorize!(user:, application:, scopes: READ, organizations:)
  end
end
