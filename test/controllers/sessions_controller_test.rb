# frozen_string_literal: true

require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "a user who has not accepted the current terms can still sign out" do
    user = users(:one)
    Agreements::Acceptance.where(subject_key: user.to_global_id.to_s).delete_all

    sign_in user
    delete session_path
    assert_redirected_to new_session_path
    assert_empty user.sessions.reload

    sign_in user
    delete session_path, as: :json
    assert_response :no_content
  end

  test "new session reloads the full page when reached from a turbo frame" do
    get new_session_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "meta[name='turbo-visit-control'][content='reload']"
  end

  test "sign-in form prefills the remembered email unless a parameter overrides it" do
    cookies[:remembered_email] = encrypt_cookie_value(:remembered_email, "remembered@example.com")

    get new_session_path
    assert_includes response.body, 'value="remembered@example.com"'
    assert_select "meta[name='turbo-visit-control'][content='reload']", count: 0

    get new_session_path(email_address: "explicit@example.com")
    assert_includes response.body, 'value="explicit@example.com"'
  end

  test "existing user receives a magic link without an authenticated session" do
    user = users(:one)

    assert_difference "MagicLink.count", 1 do
      post session_path, params: { browser_check: "1", email_address: user.email }
    end

    assert_redirected_to session_magic_link_path
    assert_predicate cookies[:pending_authentication_token], :present?
    assert_nil cookies[:session_token]
  end

  test "a sign-in the page's script never touched sends nothing, keeps the address and spends no allowance" do
    SessionsController.cache_store.expects(:increment).never

    assert_no_difference "MagicLink.count" do
      post session_path, params: { email_address: users(:one).email, utm_source: "linkedin" }
    end

    assert_redirected_to new_session_path(utm_source: "linkedin")
    assert_equal I18n.t("shared.browser_check.retry"), flash[:alert]

    follow_redirect!

    assert_select "input[name=email_address][value=?]", users(:one).email
  end

  test "valid new email creates an unverified user" do
    assert_difference ["User.count", "MagicLink.count"], 1 do
      post session_path, params: { browser_check: "1", email_address: "new@example.com" }
    end

    assert_not_predicate User.find_by!(email: "new@example.com"), :email_verified?
  end

  test "invalid email follows the same redirect without creating a record" do
    assert_no_difference ["User.count", "MagicLink.count"] do
      post session_path, params: { browser_check: "1", email_address: "not-an-email" }
    end

    assert_redirected_to session_magic_link_path
  end

  test "past the per-address cap nothing more is sent but the code form still opens for the latest code" do
    user = users(:one)
    code = user.magic_links.create!.code
    SessionsController.cache_store.stubs(:increment).returns(1, 6)

    assert_no_difference "MagicLink.count" do
      post session_path, params: { browser_check: "1", email_address: user.email }
    end

    assert_redirected_to session_magic_link_path
    assert_equal I18n.t("sessions.create.codes_recently_sent"), flash[:alert]
    assert_predicate cookies[:pending_authentication_token], :present?
    assert user.magic_links.exists?(code: code)
  end

  test "create with an invalid CSRF token redirects to a fresh form instead of erroring" do
    ActionController::Base.allow_forgery_protection = true

    assert_no_difference ["User.count", "MagicLink.count"] do
      post session_path, params: { browser_check: "1", email_address: "stale-tab@example.com" }
    end

    assert_redirected_to new_session_path
    assert_equal I18n.t("shared.errors.session_expired"), flash[:alert]

    follow_redirect!

    assert_includes response.body, 'value="stale-tab@example.com"'
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
