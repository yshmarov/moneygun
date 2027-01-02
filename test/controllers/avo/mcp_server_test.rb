# frozen_string_literal: true

require "test_helper"

# The admin panel as an MCP server. Needs the paid add-ons and a licence: docs/admin-panel.md.
class Avo::McpServerTest < ActionDispatch::IntegrationTest
  REDIRECT_URI = "http://127.0.0.1:33418/callback"

  requires_avo_pro

  setup do
    sign_in_as_admin
    https!
    @path = Rails.application.config.x.avo_mcp_path
    @resource = "https://example.com#{@path}"
  end

  test "an admin's connected client reads the panel" do
    token = authorize_client
    rpc(token, "initialize", protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" })

    assert_response :success

    resources = tool(token, "list_resources")["resources"].pluck("name")

    assert_includes resources, "PaySubscription"

    subscription = organizations(:one).set_payment_processor(:fake_processor, allow_fake: true).subscribe(name: "default", plan: "pro")

    assert_equal subscription.processor_id, tool(token, "show_record", resource: "PaySubscription", id: subscription.id.to_s).dig("fields", "processor_id")
  end

  test "server discovery without a token is challenged, so clients start sign-in" do
    post @path, as: :json, params: { jsonrpc: "2.0", id: 1, method: "server/discover", params: {} },
                headers: { "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => "2026-07-28", "Mcp-Method" => "server/discover" }

    assert_response :unauthorized
    assert_includes response.headers.fetch("WWW-Authenticate"), %(resource_metadata="https://example.com/.well-known/oauth-protected-resource#{@path}")
  end

  test "revoking a connection returns to it in the panel" do
    connection = Avo::McpServer::Connection.create!(user: users(:one), client_id: "client", client_name: "Test", slug: "test-slug")
    show_url = "https://www.example.com/admin/avo/resources/mcp_connections/#{connection.to_param}"

    post "/admin/avo/resources/mcp_connections/#{connection.id}/actions",
         params: { action_id: Avo::Actions::McpRevokeConnection.to_param, fields: { avo_resource_ids: connection.id.to_s } },
         headers: { Accept: "text/vnd.turbo-stream.html", Referer: show_url }

    assert_predicate connection.reload, :revoked?
    assert_includes response.body, %(url="#{show_url}")
  end

  test "an AI client cannot delete an organization" do
    organization = organizations(:one)
    token = authorize_client(access: "read_write", scope: "avo:read avo:write")

    assert_no_difference("Organization.count") do
      body = rpc(token, "tools/call", name: "delete_record", arguments: { resource: "Organization", id: organization.id.to_s })

      assert(body["error"] || body.dig("result", "isError"), "delete_record must be refused")
    end
  end

  test "every resource lists, shows, searches and names its actions over MCP" do
    SolidErrors::Error.create!(exception_class: "RuntimeError", message: "boom", severity: "error", fingerprint: "e" * 64).occurrences.create!(backtrace: "app/models/user.rb:1")
    Flipper::Adapters::ActiveRecord::Feature.create!(key: "sweep")
    GoodJob::Job.create!(id: SecureRandom.uuid, job_class: "TestJob", queue_name: "default", active_job_id: SecureRandom.uuid, serialized_params: {})
    organizations(:one).webhook_endpoints.create!(name: "Sweep", url: "https://receiver.example/key", events: %w[project.created])
    token = authorize_client
    resources = tool(token, "list_resources")["resources"].pluck("name")

    assert_includes resources, "SolidError"

    resources.each do |resource|
      records = tool(token, "list_records", resource:)["records"]
      tool(token, "show_record", resource:, id: records.first["id"]) if records.any?
      tool(token, "list_actions", resource:)
      search = rpc(token, "tools/call", name: "search_records", arguments: { resource:, query: "zz-no-match" })

      assert_match(/\ASearch is not configured/, search.dig("error", "message"), search.inspect) unless search["result"]
    end
  end

  test "invitations reach the AI client without their acceptance token" do
    invitation = invitations(:pending)
    token = authorize_client

    listed = tool(token, "list_records", resource: "Invitation")

    assert_includes listed["records"].pluck("id"), invitation.id.to_s
    assert_not_includes listed.to_json, invitation.token
    assert_includes tool(token, "search_records", resource: "Invitation", query: invitation.email.split("@").first).to_json, invitation.id.to_s
  end

  test "an AI client cannot grant platform admin" do
    user = users(:two)
    token = authorize_client(access: "read_write", scope: "avo:read avo:write")

    body = rpc(token, "tools/call", name: "update_record", arguments: { resource: "User", id: user.to_param, attributes: { admin: true } })

    assert(body["error"] || body.dig("result", "isError"), "granting admin must be refused")
    assert_not user.reload.admin?
    assert_includes tool(token, "show_record", resource: "User", id: user.to_param)["fields"], "admin"
  end

  test "the health tools report the checks and the database" do
    token = authorize_client

    assert_includes %w[ok error], tool(token, "healthcheck")["status"]
    assert tool(token, "database_health").key?("database_size")
  end

  test "an AI client resolves an error" do
    error = SolidErrors::Error.create!(exception_class: "RuntimeError", message: "boom", severity: "error", fingerprint: "f" * 64)
    token = authorize_client(capabilities: %w[avo:actions])

    tool(token, "run_action", resource: "SolidError", action: Avo::Actions::ResolveSolidError.to_s, record_ids: [error.id.to_s])

    assert_predicate error.reload, :resolved?
  end

  test "the app's own MCP server keeps its discovery documents" do
    get "/.well-known/oauth-authorization-server"

    assert_equal "https://example.com/oauth/token", response.parsed_body["token_endpoint"]
    get "/.well-known/oauth-authorization-server#{@path}"

    assert_equal "https://example.com#{@path}/token", response.parsed_body["token_endpoint"]
  end

  private

  def authorize_client(access: "read", scope: "avo:read", capabilities: [])
    post "#{@path}/register", as: :json, params: {
      client_name: "Test", application_type: "native", redirect_uris: [REDIRECT_URI],
      token_endpoint_auth_method: "none", grant_types: %w[authorization_code refresh_token], response_types: %w[code]
    }
    client_id = response.parsed_body.fetch("client_id")
    verifier = SecureRandom.urlsafe_base64(48)
    grant = {
      client_id:, redirect_uri: REDIRECT_URI, response_type: "code", state: "s", resource: @resource, scope:,
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false), code_challenge_method: "S256"
    }
    get "/admin/avo/mcp_server/authorize", params: grant

    assert_match %r{form-action [^;]*http://127\.0\.0\.1:33418}, response.headers.fetch("Content-Security-Policy")

    post "/admin/avo/mcp_server/authorize", params: grant.merge(access:, capabilities:, attestation: "1", decision: "approve")
    code = Rack::Utils.parse_query(URI(response.location).query).fetch("code")

    post "#{@path}/token", params: { grant_type: "authorization_code", code:, redirect_uri: REDIRECT_URI, client_id:, code_verifier: verifier, resource: @resource }
    response.parsed_body.fetch("access_token")
  end

  def rpc(token, method, **params)
    post @path, as: :json, params: { jsonrpc: "2.0", id: SecureRandom.hex(4), method:, params: },
                headers: { "Authorization" => "Bearer #{token}", "Accept" => "application/json, text/event-stream" }
    response.parsed_body
  end

  def tool(token, name, **arguments)
    body = rpc(token, "tools/call", name:, arguments:)

    assert_nil body["error"]
    assert_not body.dig("result", "isError")
    JSON.parse(body.dig("result", "content", 0, "text"))
  end
end
