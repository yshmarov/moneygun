# frozen_string_literal: true

require "test_helper"

class Organizations::TwoFactorRequirementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @organization = organizations(:one)
  end

  test "an admin with two-factor turns the requirement on and off, and both changes are audited" do
    enable_two_factor(@admin)
    sign_in @admin
    authenticate_sudo @admin

    post organization_two_factor_requirement_path(@organization)

    assert_redirected_to edit_organization_path(@organization)
    assert_predicate @organization.reload, :require_two_factor?

    delete organization_two_factor_requirement_path(@organization)

    assert_not_predicate @organization.reload, :require_two_factor?
    changes = AuditLog.where(organization: @organization, action: "organization.updated").order(:id).map { it.metadata["changes"]["require_two_factor"] }

    assert_equal [[false, true], [true, false]], changes
  end

  test "an admin without two-factor cannot require it of others" do
    sign_in @admin
    authenticate_sudo @admin

    post organization_two_factor_requirement_path(@organization)

    assert_redirected_to edit_organization_path(@organization)
    assert_equal I18n.t("organizations.two_factor_requirements.show.own_two_factor_first"), flash[:alert]
    assert_not_predicate @organization.reload, :require_two_factor?
  end

  test "changing the requirement asks for fresh proof of identity" do
    enable_two_factor(@admin)
    sign_in @admin

    post organization_two_factor_requirement_path(@organization)

    assert_redirected_to new_sudo_path
    assert_not_predicate @organization.reload, :require_two_factor?
  end

  test "a member who is not an admin cannot change it" do
    member = users(:unassociated)
    @organization.memberships.create!(user: member, role: "member")
    enable_two_factor(member)
    sign_in member
    authenticate_sudo member

    post organization_two_factor_requirement_path(@organization)

    assert_not_predicate @organization.reload, :require_two_factor?
  end

  test "the switch opens a page that asks for the code, then lists who still has to set it up" do
    enable_two_factor(@admin)
    member = users(:unassociated)
    membership = @organization.memberships.create!(user: member, role: "member")
    sign_in @admin

    get edit_organization_path(@organization)

    assert_select "form[action=?][method=get]", organization_two_factor_requirement_path(@organization)

    get organization_two_factor_requirement_path(@organization)

    assert_redirected_to new_sudo_path

    code = @admin.otp_secret
    post sudo_path, params: { code: ROTP::TOTP.new(code).now }

    assert_redirected_to organization_two_factor_requirement_path(@organization)
    follow_redirect!

    assert_select "li", text: membership.display_name
    assert_select "li", text: @admin.email, count: 0
    assert_select "form[action=?][method=post]", organization_two_factor_requirement_path(@organization)
  end

  test "an admin without two-factor is told so before any code is asked" do
    sign_in @admin

    get edit_organization_path(@organization)

    assert_select "form[action=?]", organization_two_factor_requirement_path(@organization), false
    assert_select "input[type=checkbox][disabled]"
    assert_select "a[href=?]", new_user_two_factor_path

    get organization_two_factor_requirement_path(@organization)

    assert_redirected_to edit_organization_path(@organization)
    assert_equal I18n.t("organizations.two_factor_requirements.show.own_two_factor_first"), flash[:alert]
  end

  test "once required, the page offers to stop requiring it" do
    enable_two_factor(@admin)
    @organization.update!(require_two_factor: true)
    sign_in @admin
    authenticate_sudo @admin

    get organization_two_factor_requirement_path(@organization)

    assert_response :success
    assert_select "form[action=?] input[name=_method][value=delete]", organization_two_factor_requirement_path(@organization)
  end
end
