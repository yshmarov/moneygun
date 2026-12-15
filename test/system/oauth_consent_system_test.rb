# frozen_string_literal: true

require "application_system_test_case"

# Only a browser enforces form-action on the redirect that answers the consent
# form, so no controller test can see it blocked.
class OauthConsentSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    sign_in @user
  end

  test "Connect and Cancel reach the client through its cross-origin redirect" do
    destination = callback_server { |_env| [200, { "content-type" => "text/html" }, ["Client reached"]] }
    callback = callback_server do |env|
      [303, { "location" => "#{destination.base_url}/complete?#{env.fetch('QUERY_STRING')}" }, []]
    end
    redirect_uri = "#{callback.base_url}/callback"
    completion_url = "#{destination.base_url}/complete"
    application = Oauth::Application.create!(name: "Assistant", redirect_uri:, confidential: false)
    request = oauth_authorization_path(client_id: application.uid, redirect_uri:, response_type: "code", scope: "projects:read", state: "state-1",
                                       code_challenge: "c" * 43, code_challenge_method: "S256", resource: Mcp.resource)
    visit request

    assert_current_path new_sudo_path
    fill_in "code", with: @user.magic_links.for_sudo.order(:created_at).last.code
    click_on I18n.t("users.sudo.new.submit")
    check @organization.name

    assert_axe_clean
    click_on I18n.t("oauth.authorizations.new.approve")

    assert_current_path(/\A#{Regexp.escape(completion_url)}\?code=.+&state=state-1&/, url: true)
    visit request
    click_on I18n.t("oauth.authorizations.new.deny")

    assert_current_path(/\A#{Regexp.escape(completion_url)}\?error=access_denied&/, url: true)
    assert_text "Client reached"
  end

  test "the connected apps screens are axe clean, empty and with a connection" do
    visit user_connected_apps_path

    assert_text I18n.t("users.connected_apps.index.empty_title")
    assert_axe_clean
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
    Oauth::Connection.authorize!(user: @user, application:, scopes: Oauth::Connection::SCOPES, organizations: [@organization])
    visit user_connected_apps_path

    assert_text application.name
    assert_axe_clean
    visit organization_connected_apps_path(@organization)

    assert_text application.name
    assert_axe_clean
  end

  private

  def callback_server(&app)
    Capybara::Server.new(app, host: "127.0.0.1").boot
  end
end
