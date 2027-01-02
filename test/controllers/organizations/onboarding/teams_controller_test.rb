# frozen_string_literal: true

require "test_helper"

class Organizations::Onboarding::TeamsControllerTest < ActionDispatch::IntegrationTest
  test "shows members and invitation action" do
    organization = organizations(:one)
    sign_in users(:one)

    get organization_onboarding_team_url(organization)

    assert_response :success
    assert_select "a[href=?]", new_organization_invitation_path(organization, return_to: "onboarding")
    assert_select "a[href=?]", organization_onboarding_subscription_path(organization)
  end

  test "offers a language picker that keeps the onboarding step" do
    sign_in users(:one)

    get organization_onboarding_team_url(organizations(:one))

    assert_select "header form[action=?] select[name=locale]", organization_onboarding_team_path(organizations(:one))
  end
end
