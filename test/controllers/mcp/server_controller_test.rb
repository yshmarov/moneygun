# frozen_string_literal: true

require "test_helper"

class Mcp::ServerControllerTest < ActionDispatch::IntegrationTest
  MODERN = "2026-07-28"
  CLIENT_IP = "203.0.113.7"
  ORIGIN = "https://inspector.example"
  READ = %w[projects:read members:read].freeze

  setup do
    host! "example.com"
    @user = users(:one)
    @organization = organizations(:one)
    @project = project_management_projects(:one)
    @application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
  end

  test "a pause of assistants or of the API answers 503 with a retry time" do
    connect
    Flipper.enable(:mcp_paused)
    call_tool "get_identity"

    assert_response :service_unavailable
    assert_equal Integrations::RETRY_AFTER, response.headers["Retry-After"]
    Flipper.disable(:mcp_paused)
    Flipper.enable(:integrations_paused)
    call_tool "get_identity"

    assert_response :service_unavailable
  end

  test "a mini-app switched off for an organization answers its tools with not_found" do
    connect
    Flipper.enable(:project_management_disabled, @organization)
    call_tool "list_projects", { organization_id: @organization.to_param }

    assert_response :success
    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "error", "code")
  end

  test "a page on another site may ask first, then call with a token" do
    connect
    asked = %w[authorization content-type mcp-protocol-version mcp-method mcp-name]
    options mcp_path, headers: { "Origin" => ORIGIN, "Access-Control-Request-Method" => "POST", "Access-Control-Request-Headers" => asked.join(", ") }

    assert_response :no_content
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
    assert_includes response.headers["Access-Control-Allow-Methods"].split(", "), "POST"
    assert_empty asked - response.headers["Access-Control-Allow-Headers"].downcase.split(", ")
    call_tool "get_project", { organization_id: @organization.to_param, id: @project.to_param }, headers: { "Origin" => ORIGIN }

    assert_response :success
    assert_equal @project.to_param, result.dig("structuredContent", "id")
    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
    assert_nil response.headers["Access-Control-Allow-Credentials"]
  end

  test "a page on another site can read the challenges" do
    connect
    rpc "tools/list", headers: { "Origin" => ORIGIN, "Authorization" => "Bearer unknown" }

    assert_response :unauthorized
    assert_equal ["*", "WWW-Authenticate, Retry-After"], response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Expose-Headers")
    call_tool "delete_project", { organization_id: @organization.to_param, id: @project.to_param }, headers: { "Origin" => ORIGIN }

    assert_response :forbidden
    assert_includes response.headers["WWW-Authenticate"], 'error="insufficient_scope"'
    assert_equal ["*", "WWW-Authenticate, Retry-After"], response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Expose-Headers")
  end

  test "accepts POST only, as a server without sessions or streams" do
    connect
    get mcp_path, headers: @headers

    assert_response :method_not_allowed
    assert_equal "POST", response.headers["Allow"]
    delete mcp_path, headers: @headers

    assert_response :method_not_allowed
  end

  test "a person who opens the address in a browser is sent to the connected apps page" do
    get mcp_path, headers: { "Accept" => "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" }

    assert_redirected_to user_connected_apps_url
    get mcp_path, headers: { "Accept" => "text/event-stream" }

    assert_response :method_not_allowed
  end

  test "a body that is not one JSON-RPC request, or a request under another host name, is refused" do
    connect
    post mcp_path, params: "{", headers: @headers

    assert_response :bad_request
    post mcp_path, params: [{ jsonrpc: "2.0", id: 1, method: "tools/list" }].to_json, headers: @headers

    assert_response :bad_request
    host! "www.example.com"
    rpc "tools/list", headers: { "Origin" => "http://www.example.com" }

    assert_response :forbidden
  end

  test "a request without a usable token is told where to get one, in the application's name" do
    rpc "tools/list"

    assert_response :unauthorized
    assert_equal %(Bearer scope="#{Oauth::Connection::SCOPES.join(' ')}", resource_metadata="http://example.com/.well-known/oauth-protected-resource/mcp"),
                 response.headers["WWW-Authenticate"]
    assert_includes response.body, "This is the #{Mcp.site_name} MCP server"
    assert_nil response.headers["Set-Cookie"]
    connect
    rpc "tools/list", headers: { "Authorization" => "Bearer unknown" }

    assert_response :unauthorized
    assert_includes response.headers["WWW-Authenticate"], 'error="invalid_token"'
    assert_includes response.headers["WWW-Authenticate"], "resource_metadata="
    travel 2.hours do
      rpc "tools/list"

      assert_response :unauthorized
    end
  end

  test "a token issued for another resource is refused" do
    connect(resource: "https://elsewhere.example/mcp")
    rpc "tools/list"

    assert_response :unauthorized
  end

  test "a revoked, expired or unavailable connection is refused and remembers why" do
    connect(expires_in: 100.days.to_i)
    @user.ban!
    rpc "tools/list"

    assert_response :unauthorized
    assert_equal "unavailable", @connection.reload.last_refusal_code
    @user.unban!
    travel 91.days do
      rpc "tools/list"

      assert_response :unauthorized
      assert_equal "expired", @connection.reload.last_refusal_code
    end
    @connection.revoke!
    rpc "tools/list"

    assert_response :unauthorized
  end

  test "a connection has its own request budget" do
    connect
    Rails.cache.stubs(:increment).returns(121)
    rpc "tools/list"

    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end

  test "an address is counted only for requests without a usable token, and never stored" do
    connect
    keys = []
    Rails.cache.stubs(:increment).with { |key, *| keys << key }.returns(121)
    rpc "tools/list", headers: { "Authorization" => "Bearer unknown", "REMOTE_ADDR" => CLIENT_IP }

    assert_response :too_many_requests
    assert_match %r{\Arate-limit:mcp/server:address:\h{16}\z}, keys.uniq.sole
    keys.clear
    Rails.cache.stubs(:increment).with { |key, *| keys << key }.returns(1)
    rpc "tools/list", headers: { "REMOTE_ADDR" => CLIENT_IP }

    assert_response :success
    assert_equal ["rate-limit:mcp/server:connection:#{@connection.id}"], keys.uniq
  end

  test "a tool call is not counted against the API's per-address limit, which belongs to bearer tokens" do
    connect
    keys = []
    Rails.cache.stubs(:increment).with { |key, *| keys << key }.returns(1)
    call_tool "get_identity", {}, headers: { "REMOTE_ADDR" => CLIENT_IP }

    assert_response :success
    assert_empty keys.grep(/integrations:ip:/)
    assert_includes keys, "rate-limit:integrations:token:connection:#{@connection.id}"
  end

  test "the stateless lifecycle serves what server/discover advertises, named after the site" do
    connect
    rpc "server/discover"

    assert_response :success
    assert_equal [MODERN], result["supportedVersions"]
    assert_equal({ "tools" => {} }, result["capabilities"])
    assert_equal Mcp::Server.instructions, result["instructions"]
    assert_includes result["instructions"], Mcp.site_name
    assert_equal "moneygun", result.dig("_meta", "io.modelcontextprotocol/serverInfo", "name")
    assert_equal Mcp.site_name, result.dig("_meta", "io.modelcontextprotocol/serverInfo", "title")
    assert_nil response.headers["Mcp-Session-Id"]
    rpc "tools/list"

    assert_response :success
    assert_equal Mcp::Catalog::TOOLS.map(&:name), result["tools"].pluck("name")
    assert_equal "private", result["cacheScope"]
    call_tool "get_project", { organization_id: @organization.to_param, id: @project.to_param }

    assert_response :success
    assert_equal "complete", result["resultType"]
    assert_equal @project.to_param, result.dig("structuredContent", "id")
    rpc "tools/list", headers: { "MCP-Protocol-Version" => "2099-01-01" }, version: "2099-01-01"

    assert_response :bad_request
    assert_equal [MODERN], response.parsed_body.dig("error", "data", "supported")
  end

  test "the initialize handshake of earlier revisions is served too" do
    connect
    rpc "initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "Client", version: "1" } }, legacy: nil

    assert_response :success
    assert_equal "2025-06-18", result["protocolVersion"]
    assert_equal({ "tools" => {} }, result["capabilities"])
    assert_equal Mcp::Server.instructions, result["instructions"]
    assert_nil response.headers["Mcp-Session-Id"]
    post mcp_path, params: { jsonrpc: "2.0", method: "notifications/initialized" }.to_json, headers: @headers.merge("MCP-Protocol-Version" => "2025-06-18")

    assert_response :accepted
    rpc "tools/list", legacy: "2025-06-18"

    assert_equal Mcp::Catalog::TOOLS.size, result["tools"].size
    call_tool "get_project", { organization_id: @organization.to_param, id: @project.to_param }, legacy: "2025-06-18"

    assert_equal @project.to_param, result.dig("structuredContent", "id")
    rpc "initialize", { protocolVersion: MODERN, capabilities: {}, clientInfo: { name: "Client", version: "1" } }, legacy: MODERN

    assert_equal "2025-11-25", result["protocolVersion"]
  end

  test "the server name and instructions follow the configured site name" do
    Mcp.stubs(:site_name).returns("Acme Cloud")
    connect
    rpc "server/discover"

    assert_equal ["acme-cloud", "Acme Cloud"], result.dig("_meta", "io.modelcontextprotocol/serverInfo").values_at("name", "title")
    assert_includes result["instructions"], "Acme Cloud is a multi-tenant application"
    assert_not_includes result["instructions"], "Moneygun"
  end

  test "a read tool returns the API's answer and is audited as the assistant" do
    connect
    call_tool "get_project", { organization_id: @organization.to_param, id: @project.to_param },
              headers: { "REMOTE_ADDR" => CLIENT_IP, "User-Agent" => "Assistant/1.0", "X-Request-Id" => "mcp-request-1" }

    assert_response :success
    assert_not result["isError"]
    assert_equal @project.to_param, result.dig("structuredContent", "id")
    assert_equal result["structuredContent"], JSON.parse(result.dig("content", 0, "text"))
    log = @organization.audit_logs.where(action: "integration.metadata_read").last

    assert_equal "mcp", log.actor_kind
    assert_equal memberships(:one), log.actor
    assert_equal({ "token_id" => @connection.to_param, "token_type" => "connection", "client" => "Assistant" }, log.metadata.slice("token_id", "token_type", "client"))
    assert_equal({ "request_id" => "mcp-request-1", "ip_address" => CLIENT_IP, "user_agent" => "Assistant/1.0" }, log.metadata["request"])
    assert_predicate @connection.reload, :last_successful_at?
  end

  test "a write tool acts with the person's role and is audited as the assistant" do
    connect(scopes: %w[members:read members:write projects:write])
    assert_emails 1 do
      call_tool "create_invitation", { organization_id: @organization.to_param, invitation: { email: "invited@example.test", role: "member" } }
    end

    assert_not result["isError"]
    invitation = @organization.invitations.find_by!(email: "invited@example.test")

    assert_equal Invitation.encode_id(invitation.id), result.dig("structuredContent", "id")
    assert_equal ["mcp"], @organization.audit_logs.where(subject: invitation).pluck(:actor_kind).uniq
    call_tool "create_project", { organization_id: @organization.to_param, project: { name: "From an assistant", priority: "high" } }

    assert_not result["isError"]
    created = @organization.project_management_projects.find_by!(name: "From an assistant")

    assert_equal [created.to_param, memberships(:one)], [result.dig("structuredContent", "id"), created.membership]
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    connect(user: users(:unassociated), scopes: %w[projects:write])
    call_tool "create_project", { organization_id: @organization.to_param, project: { name: "Not allowed" } }

    assert result["isError"]
    assert_equal "forbidden", result.dig("structuredContent", "error", "code")
    assert_not @organization.project_management_projects.exists?(name: "Not allowed")
  end

  test "an assistant manages webhooks, and its changes reach them" do
    connect(scopes: %w[webhooks:read webhooks:write projects:write])
    call_tool "create_webhook", { organization_id: @organization.to_param,
                                  webhook: { name: "Receiver", url: "https://receiver.example/events", events: %w[project.created] } }

    assert_not result["isError"], response.body
    endpoint = @organization.webhook_endpoints.sole

    assert_equal [endpoint.to_param, endpoint.secret], result["structuredContent"].values_at("id", "secret")
    assert_equal "mcp", @organization.audit_logs.find_by!(action: "integration.webhook_created").actor_kind
    call_tool "list_webhooks", { organization_id: @organization.to_param }

    assert_not_includes response.body, endpoint.secret
    call_tool "create_project", { organization_id: @organization.to_param, project: { name: "Announced" } }

    assert_equal "Announced", @organization.integration_events.where(event_type: "project.created").sole.data["name"]
    call_tool "delete_webhook", { organization_id: @organization.to_param, webhook_id: endpoint.to_param }

    assert_not WebhookEndpoint.exists?(endpoint.id)
  end

  test "a tool without content answers plainly" do
    connect(scopes: %w[members:write])
    invitation = @organization.invitations.create!(email: "leaving@example.test", role: "member", invited_by: @user)
    call_tool "revoke_invitation", { organization_id: @organization.to_param, id: Invitation.encode_id(invitation.id) }

    assert_not result["isError"]
    assert_equal "Done.", result.dig("content", 0, "text")
    assert_not Invitation.exists?(invitation.id)
  end

  test "only a tool that loses something is marked destructive" do
    connect
    rpc "tools/list"
    destructive = result["tools"].select { it.dig("annotations", "destructiveHint") }.pluck("name")

    assert_equal Mcp::Catalog::TOOLS.select(&:destructive?).map(&:name).sort, destructive.sort
    assert_empty %w[delete_project revoke_invitation delete_webhook rotate_webhook_secret] - destructive
  end

  test "a tool outside the connection's scopes is challenged before anything runs, for its scope and the ones already held" do
    connect
    assert_no_difference "ProjectManagement::Project.count" do
      call_tool "create_project", { organization_id: @organization.to_param, project: { name: "Needs write" } }
    end

    assert_response :forbidden
    challenge = response.headers["WWW-Authenticate"]

    assert_includes challenge, %(Bearer error="insufficient_scope", error_description="This tool needs the projects:write scope.")
    assert_includes challenge, %(scope="#{(@connection.scopes + ['projects:write']).join(' ')}")
    assert_includes challenge, %(resource_metadata="http://example.com/.well-known/oauth-protected-resource/mcp")
    assert_equal "insufficient_scope", @connection.reload.last_refusal_code
  end

  test "an organization the connection was not given answers as if it did not exist" do
    other = organizations(:two)
    other.memberships.create!(user: @user, role: "admin")
    connect
    call_tool "list_projects", { organization_id: other.to_param }

    assert result["isError"]
    assert_equal "not_found", result.dig("structuredContent", "error", "code")
    call_tool "get_identity"

    assert_equal "connection", result.dig("structuredContent", "type")
    assert_equal "Assistant", result.dig("structuredContent", "name")
    assert_equal [@organization.to_param], result.dig("structuredContent", "organizations").pluck("id")
    @connection.revoke_for!(@organization)
    call_tool "list_projects", { organization_id: @organization.to_param }

    assert_response :unauthorized
  end

  test "a blocked organization is out of reach" do
    connect
    Flipper.enable(:integrations_blocked, @organization)
    call_tool "list_projects", { organization_id: @organization.to_param }

    assert_equal "not_found", result.dig("structuredContent", "error", "code")
    call_tool "get_identity"

    assert_equal "not_found", result.dig("structuredContent", "error", "code")
  end

  test "lists page with the API's cursor" do
    other = organizations(:two)
    other.memberships.create!(user: @user, role: "admin")
    connect(organizations: [@organization, other])
    call_tool "get_identity", { limit: 1 }
    first = result["structuredContent"]

    assert_equal 1, first["organizations"].size
    call_tool "get_identity", { limit: 1, cursor: first.fetch("next_cursor") }

    assert_equal [@organization.to_param, other.to_param].sort, (first["organizations"] + result.dig("structuredContent", "organizations")).pluck("id").sort
    assert_nil result.dig("structuredContent", "next_cursor")
  end

  test "an organization created through a connection joins it" do
    connect(scopes: %w[organizations:create projects:read])
    assert_difference "Organization.count", 1 do
      call_tool "create_organization", { organization: { name: "Created by assistant" } }
    end
    created = Organization.find_by!(name: "Created by assistant")

    assert_equal created.to_param, result.dig("structuredContent", "id")
    assert_includes @connection.organizations, created
    assert_equal "mcp", created.audit_logs.find_by!(action: "integration.organization_created").actor_kind
    call_tool "list_projects", { organization_id: created.to_param }

    assert_equal "agreement_required", result.dig("structuredContent", "error", "code")
    assert_includes result.dig("structuredContent", "next_step"), "http://example.com/organizations/#{created.to_param}"
  end

  test "an empty connection lists no organization and is told to create one" do
    connect(user: users(:unassociated), scopes: %w[organizations:create], organizations: [])
    call_tool "get_identity"

    assert_empty result.dig("structuredContent", "organizations")
    assert_includes result.dig("structuredContent", "next_step"), "create_organization"
  end

  test "an API error keeps its code and fields" do
    connect(scopes: %w[projects:write])
    call_tool "create_project", { organization_id: @organization.to_param, project: { name: @project.name } }

    assert_response :success
    assert result["isError"]
    assert_equal({ "code" => "validation_failed", "fields" => ["name"] }, result.dig("structuredContent", "error"))
    assert_includes result.dig("content", 0, "text"), "validation_failed"
    User.any_instance.stubs(:terms_accepted?).returns(false)
    call_tool "create_project", { organization_id: @organization.to_param, project: { name: "Needs terms" } }

    assert_equal "agreement_required", result.dig("structuredContent", "error", "code")
  end

  test "an organization that requires two-factor authentication tells the assistant where the person sets it up" do
    @organization.update!(require_two_factor: true)
    connect
    call_tool "list_projects", { organization_id: @organization.to_param }

    assert result["isError"]
    assert_equal "two_factor_required", result.dig("structuredContent", "error", "code")
    assert_includes result.dig("structuredContent", "next_step"), new_user_two_factor_url
    enable_two_factor(@user)
    call_tool "list_projects", { organization_id: @organization.to_param }

    assert_not result["isError"]
  end

  test "arguments the tool does not declare never reach the API" do
    connect
    call_tool "list_projects", { organization_id: "#{@organization.to_param}/project_management/projects.json?x=" }

    assert result["isError"]
    assert_nil result["structuredContent"]
    call_tool "list_projects", { organization_id: "#{@organization.to_param}\n../../identity" }

    assert result["isError"]
    assert_nil result["structuredContent"]
    assert_match(/organization_id.*does not match pattern/, result.dig("content", 0, "text"))
    call_tool "list_projects", { organization_id: @organization.to_param, format: "html" }

    assert result["isError"]
    assert_nil result["structuredContent"]
  end

  test "a repeated idempotency key replays the first outcome" do
    connect(scopes: %w[members:write])
    arguments = { organization_id: @organization.to_param, invitation: { email: "once@example.test", role: "member" }, idempotency_key: "invite-1" }
    assert_difference "Invitation.count", 1 do
      call_tool "create_invitation", arguments
      first = result["structuredContent"]
      call_tool "create_invitation", arguments

      assert_equal first, result["structuredContent"]
    end
    call_tool "create_invitation", arguments.merge(invitation: { email: "twice@example.test", role: "member" })

    assert result["isError"]
    assert_equal "idempotency_key_reused", result.dig("structuredContent", "error", "code")
  end

  test "an access token is good for the MCP endpoint only" do
    connect
    get identity_path(format: :json), headers: @headers

    assert_response :unauthorized
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :unauthorized
    get identity_path(format: :json), headers: { Mcp::ApiCall::CONNECTION => @connection.to_param }

    assert_response :unauthorized
  end

  test "headers the assistant sends stay outside the request a tool runs" do
    connect(scopes: %w[members:write])
    assert_difference "Invitation.count", 2 do
      %w[first second].each do |name|
        call_tool "create_invitation", { organization_id: @organization.to_param, invitation: { email: "#{name}@example.test", role: "member" } },
                  headers: { "Idempotency-Key" => "same", "X-Forwarded-Host" => "elsewhere.example" }

        assert_not result["isError"]
      end
    end
  end

  test "every tool reaches its endpoint and returns the API's own answer" do
    connect(scopes: Oauth::Connection::SCOPES)
    examples = JSON.parse(Mcp::Catalog::DOCUMENT.read).fetch("paths")
    Mcp::Catalog::TOOLS.each do |tool|
      ids = tool.path.scan(/\{(\w+)\}/).flatten.index_with { it == "organization_id" ? @organization.to_param : "unknown" }
      parameters = examples.dig(tool.path, tool.verb, "parameters").to_a
      query = parameters.select { it["in"] == "query" && it["required"] }.to_h { [it.fetch("name"), it["example"] || it.dig("schema", "enum", 0)] }
      call_tool tool.name, ids.merge(query).merge(examples.dig(tool.path, tool.verb, "requestBody", "content", "application/json", "example").to_h)

      assert_response :success, tool.name
      assert result.key?("structuredContent") || result.dig("content", 0, "text") == "Done.", "#{tool.name}: #{response.body}"
    end
  end

  private

  def connect(user: @user, scopes: READ, organizations: [@organization], expires_in: 3600, resource: Mcp.resource)
    @connection = Oauth::Connection.authorize!(user:, application: @application, scopes:, organizations:)
    token = @connection.access_tokens.create!(application: @application, resource_owner_id: user.id, expires_in:, scopes: scopes.join(" "), resource:)
    @headers = { "Authorization" => "Bearer #{token.plaintext_token}", "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
  end

  # legacy: false sends the stateless 2026-07-28 request; a version sends that revision's header; nil sends none.
  def rpc(method, params = {}, legacy: false, version: MODERN, headers: {})
    lifecycle = { "MCP-Protocol-Version" => legacy }.compact
    if legacy == false
      params = params.merge(_meta: { "io.modelcontextprotocol/protocolVersion" => version, "io.modelcontextprotocol/clientCapabilities" => {} })
      lifecycle = { "MCP-Protocol-Version" => MODERN, "Mcp-Method" => method, "Mcp-Name" => params[:name] || params[:uri] }.compact
    end
    post mcp_path, params: { jsonrpc: "2.0", id: 1, method:, params: }.to_json,
                   headers: { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", **@headers.to_h, **lifecycle, **headers }
  end

  def call_tool(name, arguments = {}, **)
    rpc("tools/call", { name:, arguments: }, **)
  end

  def result
    response.parsed_body.fetch("result")
  end
end
