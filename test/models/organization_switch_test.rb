# frozen_string_literal: true

require "test_helper"

class OrganizationSwitchTest < ActiveSupport::TestCase
  setup do
    @target = organizations(:two)
  end

  test "rebuilds a tenant-generic page for the target organization" do
    assert_equal "/organizations/#{@target.to_param}/subscriptions", switch_from("/organizations/anything/subscriptions")
    assert_equal "/organizations/#{@target.to_param}/project_management/projects", switch_from("/organizations/anything/project_management/projects")
  end

  test "rebuilds the organization pages, which address the tenant through :id" do
    assert_equal "/organizations/#{@target.to_param}", switch_from("/organizations/anything")
    assert_equal "/organizations/#{@target.to_param}/edit", switch_from("/organizations/anything/edit")
  end

  test "falls back to the dashboard for a page addressing a record of the old tenant" do
    assert_equal dashboard_path, switch_from("/organizations/anything/project_management/projects/abc123")
  end

  test "falls back to the dashboard outside the organization scope" do
    assert_equal dashboard_path, switch_from("/users/notifications")
    assert_equal dashboard_path, switch_from("/organizations")
    assert_equal dashboard_path, switch_from("/nonsense")
  end

  private

  def switch_from(path)
    OrganizationSwitch.new(from: path).path_for(@target)
  end

  def dashboard_path
    "/organizations/#{@target.to_param}/dashboard"
  end
end
