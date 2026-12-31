# frozen_string_literal: true

require "test_helper"

class TopNavbarTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    sign_in @user
  end

  teardown { Flipper.disable(:top_navbar) }

  test "without the flag the sidebar layout stays" do
    get organizations_url

    assert_response :success
    assert_select "#navbar", count: 0
    assert_select "aside"
  end

  test "a flagged user gets the top bar and no sidebar outside an organization" do
    Flipper.enable_actor(:top_navbar, @user)

    get organizations_url

    assert_response :success
    assert_select "#navbar"
    assert_select "aside", count: 0
  end

  test "a flagged organization gets the top bar and its pages in the sidebar" do
    Flipper.enable_actor(:top_navbar, @organization)

    get organization_dashboard_url(@organization)

    assert_response :success
    assert_select "#navbar"
    assert_select "aside a[href='#{organization_project_management_projects_path(@organization)}']"
  end

  test "keyboard users reach the organization pages before the page content" do
    Flipper.enable_actor(:top_navbar, @user)

    get organization_dashboard_url(@organization)

    assert_operator response.body.index("<aside"), :<, response.body.index('id="main-content"')
  end

  test "the user menu marks Profile active on profile pages but not on notifications" do
    Flipper.enable_actor(:top_navbar, @user)

    get user_url

    assert_select "#navbar a.menu-active[href='#{user_path}']"

    get user_notifications_url

    assert_select "#navbar a.menu-active[href='#{user_path}']", count: 0
  end
end
