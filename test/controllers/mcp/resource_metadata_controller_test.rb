# frozen_string_literal: true

require "test_helper"

class Mcp::ResourceMetadataControllerTest < ActionDispatch::IntegrationTest
  PATHS = %w[/.well-known/oauth-protected-resource/mcp /.well-known/oauth-protected-resource].freeze
  PREFLIGHT = { "Origin" => "https://inspector.example", "Access-Control-Request-Method" => "GET",
                "Access-Control-Request-Headers" => "mcp-protocol-version" }.freeze

  test "the canonical resource is the address the route serves" do
    assert_equal mcp_url, Mcp.resource
  end

  test "names the MCP endpoint and its authorization server at both well-known paths, to a page on any site" do
    PATHS.each do |path|
      get path, headers: { "Origin" => "https://inspector.example" }

      assert_response :success
      assert_equal({ "resource" => Mcp.resource, "authorization_servers" => [Doorkeeper.config.issuer],
                     "scopes_supported" => Oauth::Connection::SCOPES, "bearer_methods_supported" => ["header"] },
                   response.parsed_body.slice("resource", "authorization_servers", "scopes_supported", "bearer_methods_supported"))
      assert_equal ["Moneygun", "http://example.com/openapi.json"], response.parsed_body.values_at("resource_name", "resource_documentation")
      assert_equal "*", response.headers["Access-Control-Allow-Origin"]
      options path, headers: PREFLIGHT

      assert_response :no_content
      assert_equal "*", response.headers["Access-Control-Allow-Origin"]
      assert_includes response.headers["Access-Control-Allow-Methods"].split(", "), "GET"
      assert_includes response.headers["Access-Control-Allow-Headers"].downcase.split(", "), "mcp-protocol-version"
    end
  end

  test "answers 503 with a retry time while assistant connections are paused" do
    Flipper.enable(:mcp_paused)
    get mcp_resource_metadata_path

    assert_response :service_unavailable
    assert_equal Integrations::RETRY_AFTER, response.headers["Retry-After"]
  end
end
