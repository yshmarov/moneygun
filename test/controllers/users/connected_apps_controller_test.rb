# frozen_string_literal: true

require "test_helper"

class Users::ConnectedAppsControllerTest < ActionDispatch::IntegrationTest
  READ = %w[projects:read members:read].freeze

  setup do
    @user = users(:one)
    @organization = organizations(:one)
    sign_in @user
  end

  test "lists the person's own live connections with what they reach and may do" do
    connection = connect(@user, @organization, name: "Assistant")
    connect(@user, @organization, name: "Ended assistant").revoke!
    connect(users(:two), organizations(:two), name: "Someone else's assistant")
    get user_connected_apps_path

    assert_response :success
    assert_select "code", text: Mcp.resource
    assert_select "li", text: /Assistant/ do
      assert_select "p", text: I18n.t("connected_apps.address", hosts: "assistant.example")
      assert_select "p", text: I18n.t("users.connected_apps.index.organizations", organizations: @organization.name)
      assert_select "li", text: I18n.t("integrations.scopes.projects_read")
      assert_select "li", text: I18n.t("integrations.scopes.projects_write"), count: 0
      assert_select "time[datetime=?]", connection.expires_at.iso8601
      assert_select "p", text: /#{I18n.t('integrations.tokens.never_used')}/
      assert_select "form[action=?]", user_connected_app_path(connection)
    end
    assert_not_includes response.body, "Ended assistant"
    assert_not_includes response.body, "Someone else's assistant"
  end

  test "ending a connection revokes it and records it in the organization's trail" do
    connection = connect(@user, @organization)
    delete user_connected_app_path(connection)

    assert_redirected_to user_connected_apps_path
    assert_predicate connection.reload, :revoked_at?
    assert_equal [memberships(:one)], @organization.audit_logs.where(action: "integration.connection_revoked").map(&:actor)
  end

  test "another person's connection is not found" do
    connection = connect(users(:two), organizations(:two))
    delete user_connected_app_path(connection)

    assert_response :not_found
    assert_not connection.reload.revoked_at?
  end

  test "the account page links here only while assistants are available or a connection is live" do
    get user_path

    assert_select "a[href=?]", user_connected_apps_path
    Flipper.enable(:mcp_paused)
    get user_path

    assert_select "a[href=?]", user_connected_apps_path, count: 0
    get user_connected_apps_path

    assert_response :not_found
  end

  test "while paused a live connection is still listed and can be ended" do
    connection = connect(@user, @organization)
    Flipper.enable(:mcp_paused)
    get user_path

    assert_select "a[href=?]", user_connected_apps_path
    get user_connected_apps_path

    assert_response :success
    assert_select "code", text: Mcp.resource, count: 0
    delete user_connected_app_path(connection)

    assert_redirected_to user_path
    assert_predicate connection.reload, :revoked_at?
  end

  test "a newcomer's connection, which reaches no organization yet, is listed and can be ended" do
    newcomer = users(:unassociated)
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
    connection = Oauth::Connection.authorize!(user: newcomer, application:, scopes: %w[organizations:create], organizations: [])
    sign_in newcomer
    get user_connected_apps_path

    assert_response :success
    assert_select "li", text: /Assistant/ do
      assert_select "p", text: /#{I18n.t('users.connected_apps.index.organizations', organizations: '')}/, count: 0
      assert_select "form[action=?]", user_connected_app_path(connection)
    end
    delete user_connected_app_path(connection)

    assert_predicate connection.reload, :revoked_at?
  end

  private

  def connect(user, organization, name: "Assistant")
    application = Oauth::Application.create!(name:, redirect_uri: "https://assistant.example/callback", confidential: false)
    Oauth::Connection.authorize!(user:, application:, scopes: READ, organizations: [organization])
  end
end
