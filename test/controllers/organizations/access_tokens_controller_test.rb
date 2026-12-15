# frozen_string_literal: true

require "test_helper"

class Organizations::AccessTokensControllerTest < ActionDispatch::IntegrationTest
  READ = %w[projects:read members:read].freeze

  setup do
    @organization = organizations(:one)
    sign_in users(:one)
  end

  test "creator attribution uses the organization's creation audit and survives departure" do
    creator = @organization.memberships.create!(user: users(:unassociated), role: "admin", display_name: "Morgan Taylor")
    token = Current.set(membership: creator, user: users(:unassociated)) { @organization.access_tokens.create!(name: "Automation", scopes: READ) }
    creator.destroy!
    organizations(:two).audit_logs.create!(action: "integration.token_created", mini_app: "organization", actor_kind: "member",
                                           metadata: { token_id: token.to_param, token_type: "organization", actor_name: "Other tenant" })
    get organization_access_tokens_path(@organization)

    assert_response :success
    assert_select "p", text: I18n.t("integrations.tokens.created_by", name: "Morgan Taylor")
    assert_not_includes response.body, "Other tenant"
  end

  test "missing creator attribution is explicit" do
    Current.set(membership: nil, user: nil) { @organization.access_tokens.create!(name: "Unattributed", scopes: READ) }
    get organization_access_tokens_path(@organization)

    assert_response :success
    assert_select "p", text: I18n.t("integrations.tokens.created_by", name: I18n.t("integrations.tokens.creator_not_recorded"))
  end

  test "an administrator issues an organization token once and can revoke it" do
    get new_organization_access_token_path(@organization)

    assert_redirected_to new_sudo_path
    authenticate_sudo users(:one)
    get new_organization_access_token_path(@organization)

    assert_select "input[type=checkbox][value='organizations:create']", count: 0
    assert_select "input[type=checkbox][value='projects:write']:not([checked])", count: 1
    post organization_access_tokens_path(@organization), params: { api_credential: { name: "Slack", scopes: ["", "projects:read"] } }

    assert_response :created
    raw = response.body[/mg_oat_[A-Za-z0-9_-]{43}/]
    token = Organization::AccessToken.authenticate(raw)

    assert_equal @organization, token.organization
    get organization_access_tokens_path(@organization)

    assert_not_includes response.body, raw
    delete organization_access_token_path(@organization, token)

    assert_response :see_other
    assert_predicate token.reload, :revoked_at?
  end

  test "another organization's token cannot be revoked" do
    other = organizations(:two).access_tokens.create!(name: "Other", scopes: READ)
    authenticate_sudo users(:one)
    delete organization_access_token_path(@organization, other)

    assert_response :not_found
    assert_not other.reload.revoked_at?
  end

  test "a pause permits revocation but not new tokens" do
    token = @organization.access_tokens.create!(name: "Slack", scopes: READ)
    authenticate_sudo users(:one)
    Flipper.enable(:integrations_paused)
    get organization_access_tokens_path(@organization)

    assert_select "a[href=?]", new_organization_access_token_path(@organization), count: 0
    post organization_access_tokens_path(@organization), params: { api_credential: { name: "Denied", scopes: READ } }

    assert_response :not_found
    delete organization_access_token_path(@organization, token)

    assert_predicate token.reload, :revoked_at?
  end

  test "ordinary members cannot view or issue organization tokens" do
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    sign_in users(:unassociated)
    get organization_access_tokens_path(@organization)

    assert_response :not_found
    assert_no_difference "Organization::AccessToken.count" do
      post organization_access_tokens_path(@organization), params: { api_credential: { name: "Denied", scopes: READ } }
    end
  end

  test "the settings page links administrators to the token screen" do
    get edit_organization_path(@organization)

    assert_select "a[href=?]", organization_access_tokens_path(@organization)
  end
end
