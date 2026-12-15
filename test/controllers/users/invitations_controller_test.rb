# frozen_string_literal: true

require "test_helper"

class Users::InvitationsControllerTest < ActionDispatch::IntegrationTest
  test "unauthenticated invitation stores return path and prefilled email outside the URL" do
    invitation = invitations(:pending)

    get user_invitation_path(invitation)

    assert_redirected_to new_session_path
    assert_no_match(/email_address=/, response.location)
    follow_redirect!
    assert_select "input[name=email_address][value=?]", invitation.email
  end

  test "recipient accepts invitation" do
    invitation = invitations(:pending)
    sign_in users(:unassociated)

    assert_difference "Membership.count", 1 do
      patch accept_user_invitation_path(invitation)
    end

    assert_redirected_to organization_dashboard_path(invitation.organization)
  end

  test "another user cannot act on invitation" do
    invitation = invitations(:pending)
    sign_in users(:two)

    assert_no_difference "Membership.count" do
      patch accept_user_invitation_path(invitation)
    end

    assert_response :not_found
  end

  test "a revoked invitation link leads to the invitation that replaced it" do
    old = invitations(:pending)
    user = users(:unassociated)
    old.destroy!
    replacement = Invitation.create!(organization: old.organization, email: user.email, role: "member", invited_by: users(:one))
    sign_in user

    get user_invitation_path("revoked-link-token")

    assert_redirected_to user_invitation_path(replacement)
    assert_equal I18n.t("users.invitations.show.unavailable"), flash[:alert]
  end

  test "a link with no invitation left sends the person to their organizations" do
    sign_in users(:three)

    get user_invitation_path("revoked-link-token")

    assert_redirected_to organizations_path
    assert_equal I18n.t("users.invitations.show.unavailable"), flash[:alert]
  end
end
