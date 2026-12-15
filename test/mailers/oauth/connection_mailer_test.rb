# frozen_string_literal: true

require "test_helper"

class Oauth::ConnectionMailerTest < ActionMailer::TestCase
  setup do
    @user = users(:one)
    @user.update!(locale: "en")
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
    @connection = Oauth::Connection.authorize!(user: @user, application:, scopes: %w[projects:read], organizations: [organizations(:one)])
  end

  test "tells the person which app, which organizations, when, and where to end it" do
    email = Oauth::ConnectionMailer.with(recipient: @user, connection: @connection).created
    body = email.body.encoded

    assert_equal [@user.email], email.to
    assert_equal I18n.t("oauth.connection_mailer.created.subject", site: Mcp.site_name), email.subject
    ["Assistant", I18n.t("connected_apps.address", hosts: "assistant.example"), organizations(:one).name, I18n.t("integrations.scopes.projects_read"),
     I18n.l(@connection.authorized_at.utc, format: :long), Rails.application.routes.url_helpers.user_connected_apps_url].each do |expected|
      assert_includes body, expected
    end
  end

  test "a connection that reaches no organization yet lists none" do
    empty = Oauth::Connection.authorize!(user: users(:unassociated), application: @connection.application, scopes: %w[organizations:create], organizations: [])
    body = Oauth::ConnectionMailer.with(recipient: empty.user, connection: empty).created.body.encoded

    assert_not_includes body, I18n.t("oauth.connection_mailer.created.organizations")
    assert_includes body, I18n.t("integrations.scopes.organizations_create")
  end

  test "is sent for every new connection, once it is committed" do
    assert_enqueued_email_with Oauth::ConnectionMailer, :created, params: { recipient: @user, connection: @connection } do
      @connection.run_callbacks(:commit)
    end
  end
end
