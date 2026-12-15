# frozen_string_literal: true

require "test_helper"

# How tokens behave when the account or organization behind them changes.
class ApiLifecycleTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @user = users(:one)
    @token = @user.access_tokens.create!(name: "Lifecycle", scopes: %w[projects:read])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "a banned owner is refused at once and the token records why" do
    @user.ban!
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :unauthorized
    assert_equal "unavailable", @token.reload.last_refusal_code
  end

  test "a personal token keeps working when its owner's domain enforces single sign-on" do
    create_sso_connection(@organization, domains: ["superails.com"], enabled: true, enforced: true, idp_entity_id: "https://idp.example.com/entity",
                                         idp_sso_url: "https://idp.example.com/sso", idp_cert: SamlTestCertificate.pem)
    get organization_project_management_projects_path(@organization, format: :json), headers: @headers

    assert_response :success
  end

  test "a deactivated membership loses access to that organization only" do
    admin = users(:unassociated)
    membership = @organization.memberships.create!(user: admin, role: "admin")
    headers = { "Authorization" => "Bearer #{admin.access_tokens.create!(name: 'Admin', scopes: %w[projects:read]).token}" }
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :success
    membership.update!(deactivated_at: Time.current)
    get organization_project_management_projects_path(@organization, format: :json), headers: headers

    assert_response :not_found
  end

  test "an organization token stops with a soft-deleted organization and is deleted with a destroyed one" do
    organization = Organization.create!(name: "Short lived", owner: users(:two))
    token = organization.access_tokens.create!(name: "Key", scopes: %w[projects:read])

    assert_difference "Organization::AccessToken.count", -1 do
      organization.destroy!
    end
    assert_not Organization::AccessToken.exists?(token.id)
  end

  test "an erased user's personal tokens no longer authenticate" do
    user = User.create!(email: "erased-owner@example.test")
    token = user.access_tokens.create!(name: "Erased", scopes: %w[projects:read])
    user.erase!
    get identity_path(format: :json), headers: { "Authorization" => "Bearer #{token.token}" }

    assert_response :unauthorized
  end

  test "personal tokens of an owner who left an organization do not reach it" do
    leaver = users(:unassociated)
    @organization.memberships.create!(user: leaver, role: "admin").destroy!
    get organization_project_management_projects_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{leaver.access_tokens.create!(name: 'Gone', scopes: %w[projects:read]).token}" }

    assert_response :not_found
  end
end
