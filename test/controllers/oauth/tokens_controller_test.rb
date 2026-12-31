# frozen_string_literal: true

require "test_helper"
require_relative "flow"

class Oauth::TokensControllerTest < ActionDispatch::IntegrationTest
  include OauthFlow

  test "a substituted public client still needs PKCE to exchange its code" do
    @client_id = register(token_endpoint_auth_method: "client_secret_post")

    assert_response :created
    sign_in_with_sudo
    code = approve

    exchange(code, code_verifier: nil)

    assert_response :bad_request
    assert_equal 0, Oauth::AccessToken.count

    tokens = exchange(code)

    assert_response :success
    assert_predicate Oauth::Connection.authenticate(tokens["access_token"]), :usable?
  end

  test "an https client_id connects from its metadata document, keeping only the redirect URIs we accept" do
    @client_id = "https://assistant.example/oauth/client.json"
    Doorkeeper::OAuth::ClientIdMetadataDocument.cache.clear
    Doorkeeper::HttpFetcher.any_instance.stubs(:fetch).with(@client_id).returns(
      { client_id: @client_id, client_name: "Assistant", redirect_uris: [OauthFlow::REDIRECT_URI, "assistant-app://callback"] }.to_json
    )

    tokens = connect

    assert_response :success
    assert_predicate Oauth::Connection.authenticate(tokens["access_token"]), :usable?
    application = Oauth::Application.find_by!(uid: @client_id)

    assert_equal ["assistant.example: Assistant", [OauthFlow::REDIRECT_URI], "assistant.example/oauth/client.json"],
                 [application.name, application.redirect_uris, application.client_label]
  end

  test "a code becomes a one-hour token bound to the MCP endpoint, and refreshing rotates it" do
    tokens = connect
    connection = Oauth::Connection.authenticate(tokens["access_token"])

    assert_response :success
    assert_equal [@user, [@organization], %w[projects:read members:read]], [connection.user, connection.organizations.to_a, connection.scopes]
    assert_equal ["Bearer", 3600, OauthFlow::READ], tokens.values_at("token_type", "expires_in", "scope")
    assert_nil Oauth::Connection.authenticate(tokens["access_token"], resource: "http://example.com/other")

    rotated = refresh(tokens["refresh_token"])

    assert_response :success
    assert_not_equal tokens["refresh_token"], rotated["refresh_token"]
    assert_equal connection, Oauth::Connection.authenticate(rotated["access_token"])
    assert_nil Oauth::Connection.authenticate(tokens["access_token"])
  end

  test "token secrets are stored hashed" do
    sign_in_with_sudo
    code = approve
    tokens = exchange(code)

    assert_empty Oauth::AccessToken.where(token: tokens["access_token"]).or(Oauth::AccessToken.where(refresh_token: tokens["refresh_token"]))
    assert_empty Oauth::AccessGrant.where(token: code)
  end

  test "the exchange needs the PKCE verifier, the same redirect URI and the same client" do
    sign_in_with_sudo

    { code_verifier: nil, redirect_uri: "https://assistant.example/other", client_id: register }.each do |name, value|
      exchange(approve, name => value)

      assert_response :bad_request, name
    end
    exchange(approve, code_verifier: "w" * 64)

    assert_equal "invalid_grant", response.parsed_body["error"]
    assert_equal 0, Oauth::AccessToken.count
  end

  test "a token for another resource is refused, and one that names none inherits the grant's" do
    sign_in_with_sudo
    exchange(approve, resource: "https://elsewhere.example/mcp")

    assert_equal "invalid_target", response.parsed_body["error"]
    tokens = exchange(approve, resource: nil)

    assert_predicate Oauth::Connection.authenticate(tokens["access_token"]), :present?
  end

  test "a request cannot choose its connection" do
    sign_in_with_sudo
    other = Oauth::Connection.authorize!(user: users(:two), application: Oauth::Application.find_by!(uid: client_id),
                                         scopes: %w[projects:read], organizations: [organizations(:two)])
    tokens = exchange(approve, connection_id: other.id)

    assert_equal @user, Oauth::Connection.authenticate(tokens["access_token"]).user
    rotated = refresh(tokens["refresh_token"], connection_id: other.id)

    assert_equal @user, Oauth::Connection.authenticate(rotated["access_token"]).user
    assert_empty other.access_tokens
  end

  test "a replayed code is refused and ends the connection it opened" do
    sign_in_with_sudo
    code = approve
    tokens = exchange(code)
    exchange(code)

    assert_equal "invalid_grant", response.parsed_body["error"]
    assert_nil Oauth::Connection.authenticate(tokens["access_token"])
    assert_predicate Oauth::Connection.sole, :revoked_at?
  end

  test "a used code without its verifier ends nothing" do
    sign_in_with_sudo
    code = approve
    tokens = exchange(code)
    exchange(code, code_verifier: "w" * 64)

    assert_response :bad_request
    assert_predicate Oauth::Connection.authenticate(tokens["access_token"]), :usable?
  end

  test "a replayed refresh token ends the whole connection" do
    tokens = connect
    rotated = refresh(tokens["refresh_token"])
    refresh(tokens["refresh_token"])

    assert_equal "invalid_grant", response.parsed_body["error"]
    assert_nil Oauth::Connection.authenticate(rotated["access_token"])
    assert_predicate Oauth::Connection.sole, :revoked_at?
    refresh(rotated["refresh_token"])

    assert_response :bad_request
  end

  test "a refresh fails once the connection is revoked, expired or its owner is banned" do
    tokens = connect
    travel_to(91.days.from_now) { refresh(tokens["refresh_token"]) }

    assert_equal "invalid_grant", response.parsed_body["error"]
    @user.ban!
    refresh(tokens["refresh_token"])

    assert_response :bad_request
    @user.unban!
    Oauth::Connection.sole.revoke!
    refresh(tokens["refresh_token"])

    assert_response :bad_request
    assert_equal 1, Oauth::AccessToken.count
  end

  test "a refresh cannot widen or narrow the scopes, or change the resource" do
    tokens = connect

    ["projects:read audit_log:read", "members:read"].each do |scope|
      refresh(tokens["refresh_token"], scope:)

      assert_equal "invalid_scope", response.parsed_body["error"], scope
      refresh(tokens["refresh_token"], scopes: scope)

      assert_equal "invalid_scope", response.parsed_body["error"], scope
    end
    refresh(tokens["refresh_token"], resource: "https://elsewhere.example/mcp")

    assert_equal "invalid_target", response.parsed_body["error"]
    rotated = refresh(tokens["refresh_token"], scope: "members:read projects:read")

    assert_equal %w[members:read projects:read], rotated["scope"].split.sort
  end

  test "only the authorization code and refresh token grants exist" do
    %w[password client_credentials implicit].each do |grant_type|
      post oauth_token_path, params: { grant_type:, client_id:, username: @user.email, password: "x" }

      assert_equal "unsupported_grant_type", response.parsed_body["error"], grant_type
    end
  end

  test "revoking a live token ends the connection, and only its own client can" do
    tokens = connect
    post oauth_revoke_path, params: { token: tokens["refresh_token"], client_id: register }

    assert_equal [400, "unauthorized_client"], [response.status, response.parsed_body["error"]]
    assert_predicate Oauth::Connection.sole, :usable?
    post oauth_revoke_path, params: { token: tokens["refresh_token"], token_type_hint: "refresh_token", client_id: }

    assert_response :success
    assert_predicate Oauth::Connection.sole, :revoked_at?
    assert_nil Oauth::Connection.authenticate(tokens["access_token"])
  end

  test "a stale token ends nothing when it is revoked" do
    tokens = connect
    rotated = refresh(tokens["refresh_token"])
    post oauth_revoke_path, params: { token: tokens["access_token"], client_id: }

    assert_response :success
    travel_to(2.hours.from_now) { post oauth_revoke_path, params: { token: rotated["access_token"], client_id: } }

    assert_response :success
    assert_predicate Oauth::Connection.sole, :usable?
    refresh(rotated["refresh_token"])

    assert_response :success
  end

  test "the limit is per app at an address, so one busy app does not lock out the others" do
    tokens = connect
    busy = Digest::SHA256.hexdigest(client_id)[..15]
    Oauth::TokensController.cache_store.stubs(:increment).returns(1)
    Oauth::TokensController.cache_store.stubs(:increment).with { |key, *| key.include?(busy) }.returns(61)
    refresh(tokens["refresh_token"])

    assert_response :too_many_requests
    refresh(tokens["refresh_token"], client_id: register)

    assert_equal "invalid_grant", response.parsed_body["error"]
  end

  test "an address has a ceiling of its own, whatever client_id it sends" do
    Oauth::TokensController.cache_store.stubs(:increment).returns(1)
    Oauth::TokensController.cache_store.stubs(:increment).with { |key, *| key.include?("address") }.returns(601)
    post oauth_token_path, params: { grant_type: "refresh_token", refresh_token: "x", client_id: SecureRandom.hex }

    assert_response :too_many_requests
  end

  test "the endpoints answer 503 while paused" do
    tokens = connect
    Flipper.enable(:mcp_paused)
    refresh(tokens["refresh_token"])

    assert_response :service_unavailable
    post oauth_revoke_path, params: { token: tokens["refresh_token"], client_id: }

    assert_response :service_unavailable
  end

  test "a browser on another origin may exchange, refresh and revoke, after a preflight" do
    [oauth_token_path, oauth_revoke_path].each do |path|
      process :options, path, headers: { "Origin" => "https://assistant.example", "Access-Control-Request-Method" => "POST" }

      assert_response :no_content, path
      assert_equal ["*", "POST", "Authorization, Content-Type, MCP-Protocol-Version"],
                   response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Allow-Methods", "Access-Control-Allow-Headers"), path
    end
    tokens = connect

    assert_equal "*", response.headers["Access-Control-Allow-Origin"]
    refresh("unknown")

    assert_equal [400, "*"], [response.status, response.headers["Access-Control-Allow-Origin"]]
    post oauth_revoke_path, params: { token: tokens["refresh_token"], client_id: }

    assert_equal [200, "*", nil], [response.status, response.headers["Access-Control-Allow-Origin"], response.headers["Access-Control-Allow-Credentials"]]
  end

  test "a preflight is not counted against the limit, and answers 503 while paused" do
    Oauth::TokensController.cache_store.expects(:increment).never
    process :options, oauth_token_path

    assert_response :no_content
    Flipper.enable(:mcp_paused)
    process :options, oauth_token_path

    assert_response :service_unavailable
    process :options, oauth_revoke_path

    assert_response :service_unavailable
  end
end
