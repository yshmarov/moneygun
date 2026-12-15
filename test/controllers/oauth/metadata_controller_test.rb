# frozen_string_literal: true

require "test_helper"
require_relative "flow"

class Oauth::MetadataControllerTest < ActionDispatch::IntegrationTest
  include OauthFlow

  test "describes a public-client, PKCE-only authorization server bound to its issuer" do
    get "/.well-known/oauth-authorization-server"

    assert_response :success
    assert_equal(
      {
        "issuer" => "http://example.com",
        "authorization_endpoint" => "http://example.com/oauth/authorize",
        "token_endpoint" => "http://example.com/oauth/token",
        "revocation_endpoint" => "http://example.com/oauth/revoke",
        "registration_endpoint" => "http://example.com/oauth/register",
        "scopes_supported" => Oauth::Connection::SCOPES,
        "response_types_supported" => %w[code],
        "response_modes_supported" => %w[query],
        "grant_types_supported" => %w[authorization_code refresh_token],
        "token_endpoint_auth_methods_supported" => %w[none],
        "code_challenge_methods_supported" => %w[S256],
        "authorization_response_iss_parameter_supported" => true,
        "resource_indicators_supported" => true,
        "client_id_metadata_document_supported" => true,
        "userinfo_endpoint" => nil
      },
      response.parsed_body
    )
    assert_nil response.headers["Set-Cookie"]
  end

  test "answers 503 with a retry time while paused" do
    Flipper.enable(:mcp_paused)
    get "/.well-known/oauth-authorization-server"

    assert_response :service_unavailable
    assert_equal Integrations::RETRY_AFTER, response.headers["Retry-After"]
  end

  test "Doorkeeper's application screens and token introspection are not routed" do
    %w[/oauth/applications /oauth/authorized_applications /oauth/token/info].each do |path|
      assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path(path) }
    end
    assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("/oauth/introspect", method: :post) }
  end

  test "a browser on another origin may read it, after a preflight" do
    get "/.well-known/oauth-authorization-server", headers: { "Origin" => "https://assistant.example" }

    assert_equal ["*", nil], response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Allow-Credentials")
    process :options, "/.well-known/oauth-authorization-server", headers: { "Access-Control-Request-Headers" => "mcp-protocol-version" }

    assert_response :no_content
    assert_equal ["*", "GET", "Authorization, Content-Type, MCP-Protocol-Version"],
                 response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Allow-Methods", "Access-Control-Allow-Headers")
    Flipper.enable(:mcp_paused)
    process :options, "/.well-known/oauth-authorization-server"

    assert_response :service_unavailable
  end
end
