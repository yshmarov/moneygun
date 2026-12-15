# frozen_string_literal: true

require "test_helper"

class ProjectManagement::SwitchTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @project = project_management_projects(:one)
    @user = users(:one)
  end

  test "the module is on until a flag stops it" do
    assert_predicate @organization, :project_management_enabled?
    Flipper.enable(:project_management_disabled)

    assert_not_predicate @organization, :project_management_enabled?
  end

  test "switched off, its pages are not found and the navigation drops it" do
    sign_in @user
    get organization_path(@organization)

    assert_select "a[href=?]", organization_project_management_projects_path(@organization)
    Flipper.enable(:project_management_disabled, @organization)
    get organization_path(@organization)

    assert_response :success
    assert_select "a[href=?]", organization_project_management_projects_path(@organization), count: 0
    get organization_project_management_projects_path(@organization)

    assert_response :not_found
    assert_no_changes -> { @project.reload.name } do
      patch organization_project_management_project_path(@organization, @project), params: { project: { name: "Changed" } }
    end
    assert_response :not_found
  end

  test "switched off, both kinds of token get the API's not_found and change nothing" do
    Flipper.enable(:project_management_disabled, @organization)
    [@user.access_tokens, @organization.access_tokens].each do |tokens|
      headers = { "Authorization" => "Bearer #{tokens.create!(name: 'Script', scopes: %w[projects:read projects:write]).token}", "Idempotency-Key" => "one-#{tokens.klass}" }
      get organization_project_management_projects_path(@organization, format: :json), headers: headers

      assert_response :not_found
      assert_equal "not_found", response.parsed_body.dig("error", "code")
      assert_no_difference "ProjectManagement::Project.count" do
        post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Denied" } }, headers: headers, as: :json
      end
      assert_response :not_found
      Flipper.disable(:project_management_disabled, @organization)
      post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "After #{tokens.klass}" } }, headers: headers, as: :json

      assert_response :created
      Flipper.enable(:project_management_disabled, @organization)
    end
  end

  test "switching it off for one organization leaves the others alone" do
    Flipper.enable(:project_management_disabled, organizations(:two))
    sign_in @user
    get organization_project_management_projects_path(@organization)

    assert_response :success
  end
end
