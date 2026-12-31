# frozen_string_literal: true

require "test_helper"

class Organizations::DeletionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    sign_in @user
  end

  test "the code is asked on the way in, then the page deletes the organization" do
    get organization_deletion_path(@organization)

    assert_redirected_to new_sudo_path
    follow_redirect!
    post sudo_path, params: { code: @user.magic_links.for_sudo.order(:created_at).last.code }

    assert_redirected_to organization_deletion_path(@organization)
    follow_redirect!

    assert_select "form[action=?] input[name=_method][value=delete]", organization_path(@organization)

    delete organization_path(@organization)

    assert_redirected_to organizations_path
    assert_predicate @organization.reload, :deleted?
  end

  test "the page says how long the data is kept" do
    authenticate_sudo @user

    get organization_deletion_path(@organization)

    assert_response :success
    assert_includes response.body, Rails.application.config_for(:settings).fetch(:organization_purge_after_days, 30).to_s
    assert_select "a[href=?]", organization_data_exports_path(@organization)
  end

  test "a blocked deletion says why before any code is asked" do
    Organization.any_instance.stubs(:active_subscription?).returns(true)

    get organization_deletion_path(@organization)

    assert_redirected_to organization_path(@organization)
    assert_equal I18n.t("organizations.edit.destroy_disabled.has_active_subscription"), flash[:alert]
  end

  test "only the owner can open it" do
    admin = users(:two)
    @organization.memberships.create!(user: admin, role: Membership.roles[:admin])
    sign_in admin

    get organization_deletion_path(@organization)

    assert_redirected_to organizations_path
    assert_equal I18n.t("shared.errors.not_authorized"), flash[:alert]
  end

  test "the edit page links to it instead of deleting on click" do
    get organization_path(@organization)

    assert_select "a[href=?]", organization_deletion_path(@organization)
    assert_select "a[data-turbo-method=delete][href=?]", organization_path(@organization), count: 0
  end
end
