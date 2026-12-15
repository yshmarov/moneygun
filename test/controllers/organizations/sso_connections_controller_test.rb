# frozen_string_literal: true

require "test_helper"

class Organizations::SsoConnectionsControllerTest < ActionDispatch::IntegrationTest
  test "admin can save a draft after recent authentication" do
    user = users(:one)
    sign_in user
    authenticate_sudo(user)

    assert_difference "SsoConnection.count", 1 do
      post organization_sso_connection_path(organizations(:one)), params: { sso_connection: { idp_entity_id: "draft" } }
    end
  end

  test "an admin cannot switch on enforcement before signing in through the IdP themselves" do
    user = users(:one)
    domain = user.email.split("@").last
    connection = create_sso_connection(organizations(:one), domains: [domain])
    sign_in user
    authenticate_sudo(user)

    patch organization_sso_connection_path(organizations(:one)), params: { sso_connection: sso_settings.merge(enabled: "1", enforced: "1") }

    assert_response :unprocessable_content
    assert_not_predicate connection.reload, :enforced?
    assert_includes response.body, I18n.t("activerecord.errors.models.sso_connection.attributes.enforced.sign_in_through_sso_first")
  end

  test "an admin who signed in through the IdP can switch on enforcement" do
    user = users(:one)
    domain = user.email.split("@").last
    connection = create_sso_connection(organizations(:one), domains: [domain])
    sign_in user
    user.sessions.last.update!(authentication: { "method" => "sso" })
    authenticate_sudo(user)

    patch organization_sso_connection_path(organizations(:one)), params: { sso_connection: sso_settings.merge(enabled: "1", enforced: "1") }

    assert_redirected_to organization_sso_connection_path(organizations(:one))
    assert_predicate connection.reload, :enforced?
  end

  private

  def sso_settings
    { idp_entity_id: "https://idp.example/entity", idp_sso_url: "https://idp.example/sso", idp_cert: SamlTestCertificate.pem }
  end
end
