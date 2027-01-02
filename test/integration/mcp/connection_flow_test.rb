# frozen_string_literal: true

require "test_helper"
require_relative "../../controllers/oauth/flow"

class Mcp::ConnectionFlowTest < ActionDispatch::IntegrationTest
  include OauthFlow

  setup { host! "example.com" }

  test "an assistant finds the authorization server from a refusal, connects with fewer scopes, and steps up for a write tool" do
    call_tool nil, "get_identity"

    assert_response :unauthorized
    get response.headers["WWW-Authenticate"][/resource_metadata="([^"]+)"/, 1]
    resource, issuer = response.parsed_body.values_at("resource", "authorization_servers").flatten
    get "#{issuer}/.well-known/oauth-authorization-server"

    assert_equal [Mcp.resource, issuer], [resource, response.parsed_body["issuer"]]
    tokens = connect(scope: OauthFlow::READ)
    call_tool tokens, "get_identity"

    assert_response :success
    assert_equal [@organization.to_param], tool_data.fetch("organizations").pluck("id")
    project = { organization_id: @organization.to_param, project: { name: "Stepped up" } }
    call_tool tokens, "create_project", project

    assert_response :forbidden
    stepped_up = exchange(approve(scope: response.headers["WWW-Authenticate"][/scope="([^"]+)"/, 1]))
    call_tool tokens, "get_identity"

    assert_response :unauthorized
    assert_difference "ProjectManagement::Project.count", 1 do
      call_tool stepped_up, "create_project", project
    end
    assert_not response.parsed_body.dig("result", "isError")
    call_tool refresh(stepped_up["refresh_token"]), "list_projects", { organization_id: @organization.to_param }

    assert_includes tool_data.fetch("data").pluck("name"), "Stepped up"
    call_tool stepped_up, "list_projects", { organization_id: @organization.to_param }

    assert_response :unauthorized
  end

  test "someone with no account signs up from the assistant's request, accepts the terms, and returns to the consent screen" do
    request_params = authorization_params(scope: nil)
    get oauth_authorization_path(request_params)

    assert_redirected_to new_session_path
    post session_path, params: { browser_check: "1", email_address: "newcomer@acme.example" }
    newcomer = User.find_by!(email: "newcomer@acme.example")
    post session_magic_link_path, params: { code: newcomer.magic_links.sole.code }

    assert_redirected_to user_terms_agreement_path
    submit_terms

    assert_redirected_to profile_onboarding_path
    patch update_profile_onboarding_path, params: { user: { name: "New Person" } }

    assert_redirected_to oauth_authorization_url(request_params)
    follow_redirect!

    assert_response :success
    assert_select "p", I18n.t("oauth.authorizations.new.no_organization")
    tokens = exchange(approve(organizations: [], scope: nil))
    call_tool tokens, "get_identity"

    assert_empty tool_data.fetch("organizations")
    call_tool tokens, "create_organization", { organization: { name: "Acme" } }
    created = newcomer.organizations.sole

    assert_equal created.to_param, tool_data.fetch("id")
  end

  test "someone with two-factor authentication returns to the consent screen after the code" do
    secret = ROTP::Base32.random
    @user.enable_two_factor!(secret)
    request_params = authorization_params
    get oauth_authorization_path(request_params)

    assert_redirected_to new_session_path
    post session_path, params: { browser_check: "1", email_address: @user.email }
    post session_magic_link_path, params: { code: @user.magic_links.last.code }

    assert_redirected_to new_session_two_factor_path
    post session_two_factor_path, params: { two_factor: { code: ROTP::TOTP.new(secret).now } }

    assert_redirected_to oauth_authorization_url(request_params)
    follow_redirect!

    assert_response :success
  end

  test "an uncertain creation is not repeated after the worker lease expires" do
    tokens = connect(scope: Oauth::Connection::SCOPES.join(" "))
    arguments = { organization: { name: "Uncertain setup" }, idempotency_key: "uncertain-setup" }
    call_tool tokens, "create_organization", arguments
    organization_id = tool_data.fetch("id")
    Integrations::IdempotencyKey.find_by!(key: "uncertain-setup").update!(response_status: nil, response_body: nil)

    travel 2.minutes do
      assert_no_difference "Organization.count" do
        call_tool tokens, "create_organization", arguments
      end
      assert response.parsed_body.dig("result", "isError")
      assert_equal "idempotency_key_in_progress", response.parsed_body.dig("result", "structuredContent", "error", "code")
      assert_includes next_step, "Do not retry with a new key"
      call_tool tokens, "get_identity"

      assert_includes tool_data.fetch("organizations").pluck("id"), organization_id
    end
  end

  test "a failure after creation keeps its retry receipt instead of creating again" do
    tokens = connect(scope: Oauth::Connection::SCOPES.join(" "))
    arguments = { organization: { name: "Created before failure" } }
    OrganizationsController.any_instance.stubs(:render).raises(StandardError, "response interrupted")
    call_tool tokens, "create_organization", arguments

    assert_equal 1, @user.organizations.where(name: "Created before failure").count
    OrganizationsController.any_instance.unstub(:render)
    assert_no_difference "Organization.count" do
      call_tool tokens, "create_organization", arguments
    end
    assert_equal "idempotency_key_in_progress", response.parsed_body.dig("result", "structuredContent", "error", "code")
  end

  test "an explicit new operation can intentionally create another organization with the same name" do
    tokens = connect(scope: Oauth::Connection::SCOPES.join(" "))
    assert_difference "Organization.count", 2 do
      call_tool tokens, "create_organization", organization: { name: "Same name" }
      tool_data
      call_tool tokens, "create_organization", organization: { name: "Same name" }, idempotency_key: "intentional-second-organization"
      tool_data
    end
  end

  test "removing the person from an organization ends its reach for good, even if they are added back" do
    other = organizations(:two)
    use_member(@organization, other)
    tokens = connect(scope: OauthFlow::READ, organizations: [@organization, other])
    membership = @user.memberships.find_by!(organization: @organization)
    membership.deactivate
    call_tool tokens, "list_projects", { organization_id: @organization.to_param }

    assert response.parsed_body.dig("result", "isError")
    assert_equal "not_found", response.parsed_body.dig("result", "structuredContent", "error", "code")
    call_tool tokens, "get_identity"

    assert_equal [other.to_param], tool_data.fetch("organizations").pluck("id")
    membership.reactivate
    call_tool tokens, "get_identity"

    assert_equal [other.to_param], tool_data.fetch("organizations").pluck("id")
    membership.destroy!
    @organization.memberships.create!(user: @user, role: "admin")
    call_tool tokens, "get_identity"

    assert_equal [other.to_param], tool_data.fetch("organizations").pluck("id")
    assert_not Oauth::Connection.active.reaching(@organization).exists?(user: @user)
    assert_empty AuditLog.where(actor_type: "Membership").where.not(actor_id: Membership.select(:id))
  end

  test "the last organization to leave ends the connection" do
    use_member(@organization)
    tokens = connect(scope: OauthFlow::READ)
    @user.memberships.find_by!(organization: @organization).destroy!
    call_tool tokens, "get_identity"

    assert_response :unauthorized
  end

  test "an administrator turning assistants off cuts the organization off at once" do
    tokens = connect(scope: OauthFlow::READ)
    @organization.forbid_assistants!
    call_tool tokens, "list_projects", { organization_id: @organization.to_param }

    assert_response :unauthorized
  end

  test "deleting the organization ends the connections reaching it" do
    tokens = connect(scope: OauthFlow::READ)
    @organization.erase!
    call_tool tokens, "get_identity"

    assert_response :unauthorized
    assert_not Oauth::Connection.active.reaching(@organization).exists?
  end

  test "a banned person is refused on the next call and cannot refresh" do
    tokens = connect(scope: OauthFlow::READ)
    @user.ban!
    call_tool tokens, "get_identity"

    assert_response :unauthorized
    refresh(tokens["refresh_token"])

    assert_response :bad_request
    assert_nil response.parsed_body["access_token"]
  end

  test "erasing the person removes their connections, grants and tokens" do
    use_member(@organization)
    tokens = connect(scope: OauthFlow::READ)
    approve(scope: OauthFlow::READ)
    assert @user.erase!
    call_tool tokens, "get_identity"

    assert_response :unauthorized
    assert_equal [0, 0, 0, 0], [Oauth::Connection.where(user_id: @user.id).count, Oauth::ConnectionOrganization.where.missing(:connection).count,
                                Oauth::AccessGrant.where(resource_owner_id: @user.id).count, Oauth::AccessToken.where(resource_owner_id: @user.id).count]
  end

  test "destroying a person with no footprint removes their connections, grants and tokens" do
    user = users(:unassociated)
    sign_in_with_sudo user
    @user = user
    approve(organizations: [], scope: "organizations:create")
    exchange(approve(organizations: [], scope: "organizations:create"))

    assert_predicate Oauth::Connection.where(user:), :exists?
    user.destroy!

    assert_equal [0, 0, 0], [Oauth::Connection.where(user_id: user.id).count, Oauth::AccessGrant.where(resource_owner_id: user.id).count,
                             Oauth::AccessToken.where(resource_owner_id: user.id).count]
    assert_equal 0, Oauth::ConnectionOrganization.where.missing(:connection).count
  end

  private

  # The fixture user owns their organization, which cannot be left or erased; a plain member can.
  def use_member(*organizations)
    @user = users(:unassociated)
    organizations.each { it.memberships.create!(user: @user, role: "member") }
  end

  def tool_data
    assert_response :success
    result = response.parsed_body.fetch("result")
    assert_not result["isError"], result.inspect
    result.fetch("structuredContent")
  end

  # The hint is in both places a client may show the model.
  def next_step
    result = response.parsed_body.fetch("result")
    result["content"].second&.fetch("text").tap { assert_equal [it], [result.dig("structuredContent", "next_step")] }
  end

  def submit_terms
    post accept_user_terms_agreement_path, params: { acceptance: { confirmed: "1", agreement_version_id: Agreements.current_version("user_terms").id } }
  end

  def call_tool(tokens, name, arguments = {})
    post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name:, arguments: } }.to_json,
                   headers: { "Authorization" => ("Bearer #{tokens['access_token']}" if tokens), "Content-Type" => "application/json",
                              "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => "2025-11-25" }.compact
  end
end
