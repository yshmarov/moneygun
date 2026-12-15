# frozen_string_literal: true

require "test_helper"

class OrganizationTwoFactorRequirementTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @organization.update!(require_two_factor: true)
    @member = users(:unassociated)
    @organization.memberships.create!(user: @member, role: "member")
  end

  test "a member without two-factor sets it up first, then lands on the page they asked for" do
    sign_in @member

    get organization_dashboard_path(@organization)

    assert_redirected_to new_user_two_factor_path
    assert_equal I18n.t("organizations.two_factor_required", organization: @organization.name), flash[:alert]

    authenticate_sudo @member
    get new_user_two_factor_path
    post user_two_factor_path, params: { two_factor: { code: ROTP::TOTP.new(session[:otp_setup_secret]).now } }
    follow_redirect!

    assert_select "a[href=?]", organization_dashboard_path(@organization), text: I18n.t("users.two_factor.show.done")

    get organization_dashboard_path(@organization)

    assert_response :success
  end

  test "the organization's own page is behind the same requirement" do
    sign_in @member

    get organization_path(@organization)

    assert_redirected_to new_user_two_factor_path
  end

  test "a member signed in through the organization's own single sign-on is not asked again" do
    connection = create_sso_connection(@organization, domains: ["superails.com"], enabled: true, idp_entity_id: "https://idp.example.com/entity",
                                                      idp_sso_url: "https://idp.example.com/sso", idp_cert: SamlTestCertificate.pem)
    session_record = @member.sessions.create!(authentication: { "method" => "sso", "connection_id" => connection.id, "membership_id" => 0 })
    cookies[:session_token] = session_record.token

    get organization_dashboard_path(@organization)

    assert_response :success
  end

  test "a member who already has two-factor is not interrupted" do
    enable_two_factor(@member)
    sign_in @member

    get organization_dashboard_path(@organization)

    assert_response :success
  end

  test "the requirement does not reach another organization" do
    sign_in users(:two)

    get organization_dashboard_path(organizations(:two))

    assert_response :success
  end

  test "a personal token of a member without two-factor gets two_factor_required, an organization token does not" do
    token = @member.access_tokens.create!(name: "Member", scopes: %w[projects:read members:read])
    headers = { "Authorization" => "Bearer #{token.token}" }

    get organization_memberships_path(@organization, format: :json), headers: headers

    assert_response :forbidden
    assert_equal "two_factor_required", response.parsed_body.dig("error", "code")
    assert_equal "two_factor_required", token.reload.last_refusal_code

    enable_two_factor(@member)
    get organization_memberships_path(@organization, format: :json), headers: headers

    assert_response :success

    org_token = @organization.access_tokens.create!(name: "Automation", scopes: %w[members:read])
    get organization_memberships_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{org_token.token}" }

    assert_response :success
  end

  test "a member cannot turn off two-factor while the organization requires it" do
    secret = ROTP::Base32.random
    @member.enable_two_factor!(secret)
    sign_in @member
    message = I18n.t("users.two_factor.edit.required_by", organizations: @organization.name)

    get edit_user_two_factor_path

    assert_select "p", text: message
    assert_select "input[name='two_factor[code]']", false

    delete user_two_factor_path, params: { two_factor: { code: ROTP::TOTP.new(secret).now } }

    assert_redirected_to user_path
    assert_equal message, flash[:alert]
    assert_predicate @member.reload, :two_factor_enabled?
  end
end
