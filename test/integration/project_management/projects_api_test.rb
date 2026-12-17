# frozen_string_literal: true

require "test_helper"

class ProjectManagement::ProjectsApiTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @user = users(:one)
    @token = @user.access_tokens.create!(name: "Projects", scopes: %w[projects:read projects:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "creates, updates and deletes a project as the token's user, and audits each" do
    assert_difference "@organization.project_management_projects.count", 1 do
      post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Launch", status: "planning", priority: "high", tags: %w[a b], due_date: "2027-01-29" } }, headers: @headers, as: :json
    end

    assert_response :created
    project = @organization.project_management_projects.find(ProjectManagement::Project.decode_id(response.parsed_body["id"]))

    assert_equal memberships(:one), project.membership
    assert_equal "2027-01-29", response.parsed_body["due_date"]
    assert_equal organization_project_management_project_url(@organization, project), response.headers["Location"]
    patch organization_project_management_project_path(@organization, project, format: :json), params: { project: { completion_percentage: 40 } }, headers: @headers, as: :json

    assert_response :success
    assert_equal 40, project.reload.completion_percentage
    delete organization_project_management_project_path(@organization, project, format: :json), headers: @headers

    assert_response :no_content
    assert_not ProjectManagement::Project.exists?(project.id)
    logs = @organization.audit_logs.where(action: %w[project_management.project.created project_management.project.updated project_management.project.deleted]).order(:id).last(3)

    assert_equal %w[project_management.project.created project_management.project.updated project_management.project.deleted], logs.map(&:action)
    assert_equal ["api"], logs.map(&:actor_kind).uniq
  end

  test "an organization token writes projects that belong to no member, and the audit log names the token" do
    token = @organization.access_tokens.create!(name: "Importer", scopes: %w[projects:write])
    headers = { "Authorization" => "Bearer #{token.token}" }
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Imported" } }, headers:, as: :json

    assert_response :created
    project = @organization.project_management_projects.find(ProjectManagement::Project.decode_id(response.parsed_body["id"]))

    assert_nil project.membership
    patch organization_project_management_project_path(@organization, project, format: :json), params: { project: { status: "completed" } }, headers:, as: :json

    assert_response :success
    assert_equal "completed", project.reload.status
    patch organization_project_management_project_path(@organization, project_management_projects(:two), format: :json), params: { project: { name: "Taken" } }, headers:, as: :json

    assert_response :not_found
    delete organization_project_management_project_path(@organization, project, format: :json), headers: headers

    assert_response :no_content
    logs = @organization.audit_logs.where(action: %w[project_management.project.created project_management.project.updated project_management.project.deleted]).order(:id).last(3)

    assert_equal [["api", token]], logs.map { [it.actor_kind, it.actor] }.uniq
  end

  test "the web pages show a project that no member created" do
    project = @organization.project_management_projects.create!(name: "Imported")
    sign_in @user
    [organization_project_management_projects_path(@organization), organization_project_management_project_path(@organization, project), edit_organization_project_management_project_path(@organization, project)].each do |path|
      get path

      assert_response :success, path
    end
  end

  test "validation errors name fields without echoing values" do
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "" } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal ["name"], response.parsed_body.dig("error", "fields")
    patch organization_project_management_project_path(@organization, project_management_projects(:one), format: :json), params: { project: { status: "secret", completion_percentage: 400 } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal %w[completion_percentage status], response.parsed_body.dig("error", "fields").sort
  end

  test "a malformed JSON body is a bad request, whatever the Accept header says" do
    path = organization_project_management_projects_path(@organization, format: :json)
    [{}, { "Accept" => "*/*" }].each do |accept|
      post path, params: '{"project":', headers: @headers.merge("Content-Type" => "application/json").merge(accept)

      assert_response :bad_request
      assert_equal "invalid_request", response.parsed_body.dig("error", "code")
    end
  end

  test "only the scalar allowlist is writable and the body must be well formed" do
    denied = { name: "Denied" }
    [{ budget: 1 }, { secret_token: "x" }, { contact_email: "a@b.c" }, { organization_id: 1 }, { membership_id: 1 }].each do |extra|
      post organization_project_management_projects_path(@organization, format: :json), params: { project: denied.merge(extra) }, headers: @headers, as: :json

      assert_response :bad_request
    end
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Bad date", due_date: "tomorrow" } }, headers: @headers, as: :json

    assert_response :bad_request
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: ["array"] } }, headers: @headers, as: :json

    assert_response :bad_request
    assert_equal 1, @organization.project_management_projects.count
  end

  test "a non-administrator and read-only tokens cannot write" do
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    member_token = users(:unassociated).access_tokens.create!(name: "Member", scopes: %w[projects:write])
    read = @user.access_tokens.create!(name: "Read", scopes: %w[projects:read])
    organization_token = @organization.access_tokens.create!(name: "Org", scopes: %w[projects:read])
    [member_token, read, organization_token].each do |token|
      assert_no_difference "ProjectManagement::Project.count" do
        post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Denied" } }, headers: { "Authorization" => "Bearer #{token.token}" }, as: :json
      end

      assert_response :forbidden
    end
  end
end
