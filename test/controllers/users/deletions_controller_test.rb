# frozen_string_literal: true

require "test_helper"

class Users::DeletionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "closing@example.com", email_verified_at: Time.current, onboarding_completed_at: Time.current)
    accept_agreement "user_terms", subject: @user
    sign_in @user
  end

  test "the code is asked on the way in, then the page deletes the account" do
    get user_deletion_path

    assert_redirected_to new_sudo_path
    follow_redirect!
    post sudo_path, params: { code: @user.magic_links.for_sudo.order(:created_at).last.code }

    assert_redirected_to user_deletion_path
    follow_redirect!

    assert_select "form[action=?] input[name=_method][value=delete]", user_path

    assert_difference "User.count", -1 do
      delete user_path
    end
  end

  test "the page names the organizations the person will leave" do
    organizations(:one).memberships.create!(user: @user, role: "member")
    authenticate_sudo @user

    get user_deletion_path

    assert_match I18n.t("users.deletions.show.organizations", organizations: organizations(:one).name), response.body
  end

  test "a blocked deletion says why before any code is asked" do
    Organization.create!(name: "Owned by closing user", owner: @user)

    get user_deletion_path

    assert_redirected_to user_path
    assert_equal I18n.t("users.security.delete_account_disabled.owns_organizations"), flash[:alert]
  end

  test "the account page links to it instead of deleting on click" do
    get user_path

    assert_select "a[href=?]", user_deletion_path
    assert_select "a[data-turbo-method=delete][href=?]", user_path, count: 0
  end
end
