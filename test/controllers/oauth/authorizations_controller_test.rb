# frozen_string_literal: true

require "test_helper"
require_relative "flow"

class Oauth::AuthorizationsControllerTest < ActionDispatch::IntegrationTest
  include OauthFlow

  test "a signed-out person signs in and comes back to the same request" do
    get oauth_authorization_path(authorization_params)

    assert_redirected_to new_session_path
    assert_equal oauth_authorization_url(authorization_params), session[:return_to_after_authenticating]
  end

  test "consent needs fresh authentication, then returns to the same request" do
    sign_in @user
    get oauth_authorization_path(authorization_params)

    assert_redirected_to new_sudo_path
    authenticate_sudo @user

    assert_redirected_to oauth_authorization_path(authorization_params)
    post oauth_authorization_path, params: authorization_params.merge(organization_ids: [@organization.to_param])

    assert_response :see_other
  end

  test "the screen names the app, where the code goes, the permissions and the organizations" do
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params)

    assert_response :success
    assert_select "h1", I18n.t("oauth.authorizations.new.title", app: "Assistant", site: Mcp.site_name)
    assert_select "strong", "assistant.example"
    assert_select "li", I18n.t("integrations.scopes.projects_read")
    assert_select "input[type=checkbox][name='organization_ids[]'][value=?][checked]", @organization.to_param
    assert_select "input[type=hidden][name=resource][value=?]", Mcp.resource
    assert_select "input[name=connection_id]", count: 0
  end

  test "only the consent document relaxes the redirect-chain policy" do
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params)

    policy = response.headers.fetch("Content-Security-Policy")

    assert_not_includes policy, "form-action"
    assert_includes policy, "script-src 'self'"

    get root_path

    assert_includes response.headers.fetch("Content-Security-Policy"), "form-action 'self'"
  end

  test "approving creates the connection, emails the person and returns a code with the issuer" do
    sign_in_with_sudo

    assert_enqueued_emails 1 do
      approve
    end

    assert_response :see_other
    assert_equal REDIRECT_URI, response.location.split("?").first
    assert_equal ["state-1", "http://example.com"], redirect_params.values_at("state", "iss")
    connection = Oauth::Connection.sole

    assert_equal [@user, [@organization], %w[projects:read members:read]], [connection.user, connection.organizations.to_a, connection.scopes]
    assert_equal [connection], Oauth::AccessGrant.all.map(&:connection)
  end

  # With forgery protection on, as in production: a form's token is valid only
  # for that form's method, so Cancel inside the POST form answered 422.
  test "Cancel returns access_denied and connects nothing" do
    sign_in_with_sudo
    ActionController::Base.allow_forgery_protection = true
    get oauth_authorization_path(authorization_params)

    button = css_select("button").find { it.text.strip == I18n.t("oauth.authorizations.new.deny") }
    form = button.ancestors("form").first
    fields = form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }
    fields[button["name"]] = button["value"] if button["name"]
    post form["action"], params: fields

    assert_response :see_other
    assert_equal ["access_denied", "state-1", "http://example.com"], redirect_params.values_at("error", "state", "iss")
    assert_equal 0, Oauth::Connection.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "an unknown client or redirect URI is explained to the person, before sign-in and without a redirect" do
    get oauth_authorization_path(authorization_params(client_id: "unknown"))

    assert_response :unauthorized
    assert_select "h1", I18n.t("oauth.authorizations.error.title")
    get oauth_authorization_path(authorization_params(redirect_uri: "https://assistant.example/callback/other"))

    assert_response :bad_request
    sign_in_with_sudo
    post oauth_authorization_path, params: authorization_params(redirect_uri: "https://evil.example/callback").merge(organization_ids: [@organization.to_param])

    assert_response :bad_request
    assert_equal 0, Oauth::Connection.count
  end

  test "a request the server cannot grant is refused on a page, never by a redirect to the app" do
    refusals = [
      { code_challenge: nil }, { code_challenge_method: "plain" }, { resource: nil }, { resource: "https://elsewhere.example/mcp" },
      { scope: "reports:write" }, { scope: "projects:read invitations:respond" }, { response_type: "token" }, { response_type: "bogus" },
      { response_mode: "form_post" }, { response_mode: "fragment" }
    ]

    refusals.each do |overrides|
      get oauth_authorization_path(authorization_params(**overrides))

      assert_equal [400, nil], [response.status, response.location], overrides
    end
    sign_in_with_sudo
    refusals.each do |overrides|
      get oauth_authorization_path(authorization_params(**overrides))

      assert_equal [400, nil], [response.status, response.location], overrides
      post oauth_authorization_path, params: authorization_params(**overrides).merge(organization_ids: [@organization.to_param])

      assert_equal [400, nil], [response.status, response.location], overrides
    end

    assert_select "h1", I18n.t("oauth.authorizations.error.title")
    assert_equal 0, Oauth::AccessGrant.count
  end

  test "every scope a connection may hold can be requested" do
    assert_equal Oauth::Connection::SCOPES.sort, Doorkeeper.config.scopes.to_a.sort
    sign_in_with_sudo
    approve(scope: Oauth::Connection::SCOPES.join(" "))

    assert_equal Oauth::Connection::SCOPES, Oauth::Connection.sole.scopes
  end

  test "a request without a scope gets every scope, as the metadata advertises" do
    sign_in_with_sudo
    approve(scope: nil)

    assert_equal Oauth::Connection::SCOPES, Oauth::Connection.sole.scopes
  end

  test "only organizations the screen offered can be chosen" do
    sign_in_with_sudo
    outsider = organizations(:two)
    blocked = Organization.create!(name: "Blocked", owner: @user)
    Flipper.enable(:integrations_blocked, blocked)

    [[outsider], [@organization, outsider], [blocked], []].each do |organizations|
      approve(organizations:)

      assert_response :unprocessable_content
    end

    assert_equal I18n.t("oauth.authorizations.create.choose_organization"), flash[:alert]
    assert_equal 0, Oauth::Connection.count
  end

  test "the connection is chosen by the server, never by the request" do
    sign_in_with_sudo
    other = Oauth::Connection.authorize!(user: users(:two), application: Oauth::Application.find_by!(uid: client_id),
                                         scopes: %w[projects:read], organizations: [organizations(:two)])
    approve(connection_id: other.id)

    assert_equal @user, Oauth::AccessGrant.sole.connection.user
  end

  test "consent is asked again while a connection is live, with its organizations ticked" do
    second = @user.memberships.create!(organization: organizations(:two), role: "admin").organization
    sign_in_with_sudo
    exchange(approve(organizations: [second]))
    get oauth_authorization_path(authorization_params(scope: "projects:read audit_log:read"))

    assert_response :success
    assert_select "input[type=checkbox][value=?][checked]", second.to_param
    assert_select "input[type=checkbox][value=?]:not([checked])", @organization.to_param
    earlier = Oauth::Connection.sole
    approve(organizations: [second], scope: "projects:read audit_log:read")

    assert_predicate earlier.reload, :revoked_at?
    assert_equal %w[projects:read audit_log:read], Oauth::Connection.active.sole.scopes
  end

  test "someone with no organization to connect sees why, and is not sent anywhere" do
    sign_in_with_sudo
    Flipper.enable(:integrations_blocked, @organization)
    get oauth_authorization_path(authorization_params)

    assert_response :forbidden
    assert_select "h1", I18n.t("oauth.authorizations.unavailable.title")
    assert_select "p", I18n.t("oauth.authorizations.unavailable.body")
    approve

    assert_response :forbidden
    assert_equal 0, Oauth::Connection.count
  end

  test "a member whose organization turned off assistants is directed to their admin" do
    sign_in_with_sudo
    @organization.forbid_assistants!
    approve

    assert_response :forbidden
    assert_select "p", I18n.t("oauth.authorizations.unavailable.blocked_by_organization", settings: I18n.t("organizations.connected_apps.index.title"))
    assert_equal 0, Oauth::AccessGrant.count
  end

  test "someone with no organization connects an app that can create their first one" do
    newcomer = users(:unassociated)
    sign_in_with_sudo newcomer
    get oauth_authorization_path(authorization_params(scope: "organizations:create projects:write"))

    assert_response :success
    assert_select "p", I18n.t("oauth.authorizations.new.no_organization")
    assert_select "input[name='organization_ids[]']", count: 0
    assert_enqueued_emails 1 do
      approve(organizations: [], scope: "organizations:create projects:write")
    end

    assert_response :see_other
    connection = Oauth::Connection.sole

    assert_equal [newcomer, []], [connection.user, connection.organizations.to_a]
  end

  test "an empty connection needs the scope that creates an organization" do
    sign_in_with_sudo users(:unassociated)
    approve(organizations: [])

    assert_response :forbidden
    sign_in_with_sudo
    Flipper.enable(:integrations_blocked, @organization)
    approve(organizations: [], scope: "organizations:create")

    assert_response :forbidden
    assert_equal 0, Oauth::Connection.count
  end

  test "a member may leave every organization unticked when the app only creates new ones" do
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params(scope: "organizations:create projects:write"))

    assert_select "p", I18n.t("oauth.authorizations.new.choose_none")
    approve(organizations: [], scope: "organizations:create projects:write")

    assert_response :see_other
    assert_empty Oauth::Connection.sole.organizations
  end

  test "the consent form is protected against forgery" do
    sign_in_with_sudo
    ActionController::Base.allow_forgery_protection = true
    approve

    assert_response :unprocessable_content
    assert_equal 0, Oauth::Connection.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "an API token cannot stand in for the signed-in person" do
    token = @user.access_tokens.create!(name: "Script", scopes: %w[projects:read])
    post oauth_authorization_path, params: authorization_params.merge(organization_ids: [@organization.to_param]),
                                   headers: { "Authorization" => "Bearer #{token.token}" }

    assert_response :not_found
    assert_equal 0, Oauth::Connection.count
  end

  test "a pause answers 503 with a retry time on every action" do
    sign_in_with_sudo
    Flipper.enable(:mcp_paused)
    get oauth_authorization_path(authorization_params)

    assert_response :service_unavailable
    assert_equal Integrations::RETRY_AFTER, response.headers["Retry-After"]
    approve

    assert_response :service_unavailable
    delete oauth_authorization_path, params: authorization_params

    assert_response :service_unavailable
  end

  test "requests are rate limited before sign-in, valid or not" do
    request_params = authorization_params
    Oauth::AuthorizationsController.cache_store.stubs(:increment).returns(31)
    get oauth_authorization_path(request_params)

    assert_response :too_many_requests
    get oauth_authorization_path(request_params.merge(response_type: "bogus"))

    assert_response :too_many_requests
  end

  test "Cursor's callback is honoured as registered, and no other address under its scheme" do
    callback = "cursor://anysphere.cursor-mcp/oauth/callback"
    cursor = register(redirect_uris: [callback])
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params(client_id: cursor, redirect_uri: callback))

    assert_response :success
    assert_select "strong", "cursor://anysphere.cursor-mcp"
    approve(client_id: cursor, redirect_uri: callback)

    assert_response :see_other
    assert_equal callback, response.location.split("?").first
    get oauth_authorization_path(authorization_params(client_id: cursor, redirect_uri: "cursor://anysphere.cursor-deeplink/mcp/install?name=x"))

    assert_equal [400, nil], [response.status, response.location]
  end

  test "the screen warns that inviting members can hand out administrator access, only when that is asked for" do
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params)

    assert_select ".alert", count: 0
    get oauth_authorization_path(authorization_params(scope: "projects:read members:write"))

    assert_select ".alert p", I18n.t("oauth.authorizations.new.invites_warning")
  end

  test "the consent screen stays same-origin" do
    sign_in_with_sudo
    get oauth_authorization_path(authorization_params), headers: { "Origin" => "https://assistant.example" }

    assert_response :success
    assert_nil response.headers["Access-Control-Allow-Origin"]
    assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("/oauth/authorize", method: :options) }
  end
end
