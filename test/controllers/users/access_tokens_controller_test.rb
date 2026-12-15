# frozen_string_literal: true

require "test_helper"

class Users::AccessTokensControllerTest < ActionDispatch::IntegrationTest
  READ = %w[projects:read members:read].freeze

  setup do
    @user = users(:one)
    sign_in @user
  end

  test "expired and revoked tokens are labelled and cannot appear enabled" do
    expired = @user.access_tokens.create!(name: "Expired", scopes: READ)
    travel 1.day do
      @user.access_tokens.create!(name: "Active", scopes: READ)
      @user.access_tokens.create!(name: "Revoked", scopes: READ).revoke!
    end
    travel_to expired.expires_at, with_usec: true do
      sign_in @user
      get user_access_tokens_path

      assert_response :success
      assert_select "button[role=switch][aria-checked=true]", count: 1
      %w[expired revoked].each do |status|
        assert_select "input[disabled]:not([checked])"
        assert_select "span", text: I18n.t("integrations.tokens.statuses.#{status}")
      end
    end
  end

  test "refusals are explained in the selected language with an unknown-code fallback" do
    token = @user.access_tokens.create!(name: "Integration", scopes: READ)
    token.record_activity(:refused, code: "insufficient_scope")
    @user.update!(locale: "fr")
    get user_access_tokens_path

    assert_response :success
    assert_select "p", text: /#{Regexp.escape(I18n.t('integrations.tokens.refusals.insufficient_scope', locale: :fr))}/
    token.update!(last_refusal_code: "future_code")
    get user_access_tokens_path

    assert_select "p", text: /#{Regexp.escape(I18n.t('integrations.tokens.refusals.unknown', locale: :fr))}/
  end

  test "token activity distinguishes never used credentials from dated activity" do
    token = @user.access_tokens.create!(name: "Activity", scopes: READ)
    get user_access_tokens_path

    assert_select "p", text: /#{I18n.t('integrations.tokens.never_used')}/
    token.update!(last_used_at: 2.hours.ago)
    get user_access_tokens_path

    assert_select "p", text: /#{I18n.t('integrations.tokens.never_used')}/, count: 0
    assert_select "time[datetime=?]", token.last_used_at.iso8601
  end

  test "management requires fresh authentication and stops while paused" do
    get new_user_access_token_path

    assert_redirected_to new_sudo_path
    Flipper.enable(:integrations_paused)
    get user_access_tokens_path

    assert_response :not_found
  end

  test "the creation form explains the active credential limit" do
    authenticate_sudo @user
    User::AccessToken::ACTIVE_LIMIT.times { @user.access_tokens.create!(name: "Existing", scopes: READ) }
    assert_no_difference "User::AccessToken.count" do
      post user_access_tokens_path, params: { api_credential: { name: "Overflow", scopes: READ } }
    end

    assert_response :unprocessable_content
    assert_includes response.body, I18n.t("integrations.tokens.limit", limit: User::AccessToken::ACTIVE_LIMIT)
  end

  test "read permissions are preselected and write permissions are opt-in" do
    authenticate_sudo @user
    get new_user_access_token_path

    assert_select "input[type=checkbox][value='projects:read'][checked]"
    assert_select "input[type=checkbox][value='organizations:create']:not([checked])"
    post user_access_tokens_path, params: { api_credential: { name: "Setup", scopes: ["", "projects:read", "organizations:create"] } }

    assert_response :created
    raw = response.body[/mg_pat_[A-Za-z0-9_-]{43}/]

    assert_equal %w[projects:read organizations:create], User::AccessToken.authenticate(raw).scopes
    get user_access_tokens_path

    assert_not_includes response.body, raw
    assert_select "li", text: /#{I18n.t('integrations.tokens.granted')}:\s*#{I18n.t('integrations.scopes.organizations_create')}/
    assert_select "li", text: /#{I18n.t('integrations.tokens.denied')}:\s*#{I18n.t('integrations.scopes.members_write')}/
    assert AuditLog.exists?(action: "integration.token_created", actor_kind: "user", actor: @user)
  end

  test "creates and shows a secret once then revokes the credential" do
    authenticate_sudo @user
    post user_access_tokens_path, params: { api_credential: { name: "Example", scopes: READ } }

    assert_response :created
    token = User::AccessToken.authenticate(response.body[/mg_pat_[A-Za-z0-9_-]{43}/])
    delete user_access_token_path(token)

    assert_response :see_other
    assert_predicate token.reload, :revoked_at?
  end

  test "another person's token cannot be revoked" do
    other = users(:two).access_tokens.create!(name: "Other", scopes: READ)
    authenticate_sudo @user
    delete user_access_token_path(other)

    assert_response :not_found
    assert_not other.reload.revoked_at?
  end

  test "a pause permits revocation but not new credentials" do
    token = @user.access_tokens.create!(name: "Existing", scopes: READ)
    authenticate_sudo @user
    Flipper.enable(:integrations_paused)
    get user_access_tokens_path

    assert_response :success
    assert_select "a[href=?]", new_user_access_token_path, count: 0
    post user_access_tokens_path, params: { api_credential: { name: "Denied", scopes: READ } }

    assert_response :not_found
    delete user_access_token_path(token)

    assert_response :see_other
    assert_predicate token.reload, :revoked_at?
  end

  test "the account page links to the token screen" do
    get user_path

    assert_select "a[href=?]", user_access_tokens_path
  end
end
