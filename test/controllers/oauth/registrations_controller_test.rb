# frozen_string_literal: true

require "test_helper"
require_relative "flow"

class Oauth::RegistrationsControllerTest < ActionDispatch::IntegrationTest
  include OauthFlow

  test "registers a public client and answers with what it stored" do
    register(redirect_uris: [REDIRECT_URI, "http://localhost:4100/callback"], scope: "projects:read", client_uri: "https://assistant.example",
             token_endpoint_auth_method: "none", grant_types: %w[authorization_code refresh_token], response_types: %w[code])

    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    application = Oauth::Application.sole

    assert_equal(
      {
        "client_id" => application.uid, "client_id_issued_at" => application.created_at.to_i, "client_name" => "Assistant",
        "redirect_uris" => [REDIRECT_URI, "http://localhost:4100/callback"], "grant_types" => %w[authorization_code refresh_token],
        "response_types" => %w[code], "token_endpoint_auth_method" => "none"
      },
      response.parsed_body
    )
    assert_equal [false, nil, ""], [application.confidential, application.secret, application.scopes.to_s]
  end

  test "a client without a name is called by where it sends people" do
    register(client_name: nil)

    assert_equal "assistant.example", Oauth::Application.sole.name
  end

  test "accepts https and loopback http only, and none of our own hosts" do
    Rails.application.config.stubs(:hosts).returns(["app.example.com", /internal/])
    accepted = %w[
      https://assistant.example/cb http://127.0.0.1:4100/cb http://[::1]:4100/cb http://localhost/cb https://203.0.113.7/cb
      https://xn--80ak6aa92e.example/cb cursor://anysphere.cursor-mcp/oauth/callback
    ]
    refused = %w[
      http://assistant.example/cb https://user@assistant.example/cb https://assistant.example/cb#fragment javascript:alert(1)
      cursor://anysphere.cursor-deeplink/mcp/install?name=x&config=y cursor://anysphere.cursor-mcp/oauth/callback?next=x
      cursor://anysphere.cursor-mcp/oauth/callback/more cursor://anysphere.cursor-mcp/ cursor://elsewhere/oauth/callback
      CURSOR://anysphere.cursor-mcp/oauth/callback search-ms://query=x intent://assistant.example/cb urn:ietf:wg:oauth:2.0:oob
      /cb https:///cb ftp://assistant.example/cb https://example.com/session/new https://EXAMPLE.com./cb
      https://app.example.com/organizations https://secure.ethicsportal%2eeu/organizations https://SECURE.ethicsportal.eu/cb
      https://assistant.example./cb https://2130706433/cb https://0x7f000001/cb https://127.1/cb https://[::ffff:7f00:1]/cb
    ]

    assert_empty(accepted.reject { Oauth::Application.new(name: "App", redirect_uri: it, confidential: false).valid? })
    assert_empty(refused.select { Oauth::Application.new(name: "App", redirect_uri: it, confidential: false).valid? })
  end

  test "an app is shown with where it sends people" do
    application = Oauth::Application.new(redirect_uri: "https://assistant.example/a https://assistant.example/b http://localhost:4100/cb")

    assert_equal "assistant.example, localhost", application.redirect_hosts
    application.redirect_uri = "cursor://anysphere.cursor-mcp/oauth/callback"

    assert_equal "cursor://anysphere.cursor-mcp", application.redirect_hosts
  end

  test "refuses redirect URIs it cannot accept" do
    invalid = [nil, [], "https://assistant.example/cb", [42], ["http://assistant.example/cb"], [REDIRECT_URI, "javascript:alert(1)"],
               Array.new(11) { "https://assistant.example/#{it}" }, ["https://assistant.example/#{'a' * 4000}"]]

    invalid.each do |redirect_uris|
      register(redirect_uris:)

      assert_equal [400, "invalid_redirect_uri"], [response.status, response.parsed_body["error"]], redirect_uris.inspect.first(80)
    end

    assert_equal 0, Oauth::Application.count
  end

  test "a client asking for a secret is registered as a public client" do
    %w[client_secret_basic client_secret_post private_key_jwt].each do |method|
      register(token_endpoint_auth_method: method)

      assert_equal [201, "none"], [response.status, response.parsed_body["token_endpoint_auth_method"]], method
      assert_nil response.parsed_body["client_secret"]
    end

    assert_equal [[false, nil]] * 3, Oauth::Application.pluck(:confidential, :secret)
  end

  test "refuses other grants and malformed metadata" do
    invalid = [
      { token_endpoint_auth_method: %w[none] }, { grant_types: %w[authorization_code client_credentials] }, { grant_types: "authorization_code" }, { response_types: %w[token] },
      { client_name: "a" * 101 }, { client_name: "Assistant\nSecond line" }, { client_name: "Assistant\u202Etnatsissa" }, { client_name: "Assis\u200Btant" },
      { client_name: { nested: "name" } }
    ]

    invalid.each do |metadata|
      register(**metadata)

      assert_equal [400, "invalid_client_metadata"], [response.status, response.parsed_body["error"]], metadata
    end

    assert_equal 0, Oauth::Application.count
  end

  test "refuses a body that is not a JSON object, or is too large" do
    post oauth_registration_path, params: "[]", headers: { "CONTENT_TYPE" => "application/json" }

    assert_response :bad_request
    post oauth_registration_path, params: "{", headers: { "CONTENT_TYPE" => "application/json" }

    assert_response :bad_request
    post oauth_registration_path, params: { client_name: "a" * 17.kilobytes, redirect_uris: [REDIRECT_URI] }.to_json,
                                  headers: { "CONTENT_TYPE" => "application/json" }

    assert_response :content_too_large
  end

  test "is rate limited by a hashed address, and answers 503 while paused" do
    Oauth::RegistrationsController.cache_store.expects(:increment).with { |key, *| key.exclude?("127.0.0.1") }.returns(21)
    register

    assert_response :too_many_requests
    Flipper.enable(:mcp_paused)
    register

    assert_response :service_unavailable
    assert_equal 0, Oauth::Application.count
  end

  test "a browser on another origin may register, after a preflight" do
    process :options, oauth_registration_path, headers: { "Origin" => "https://assistant.example", "Access-Control-Request-Method" => "POST" }

    assert_response :no_content
    assert_equal ["*", "POST", "Authorization, Content-Type, MCP-Protocol-Version"],
                 response.headers.values_at("Access-Control-Allow-Origin", "Access-Control-Allow-Methods", "Access-Control-Allow-Headers")
    register
    allowed = response.headers["Access-Control-Allow-Origin"]
    register(redirect_uris: nil)

    assert_equal ["*", "*", nil], [allowed, response.headers["Access-Control-Allow-Origin"], response.headers["Access-Control-Allow-Credentials"]]
    Flipper.enable(:mcp_paused)
    process :options, oauth_registration_path

    assert_response :service_unavailable
  end
end
