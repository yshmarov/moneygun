# frozen_string_literal: true

require "test_helper"

class OrganizationSwitcherTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    @other = organizations(:two)
    sign_in @user
  end

  test "switching organizations keeps the current page when the other membership allows it" do
    @other.memberships.create!(user: @user, role: :member)

    get organization_memberships_url(@organization)

    load_switcher

    assert_select "a[href=?]", organization_memberships_path(@other)
    assert_no_match @organization.name, response.body
  end

  test "switching organizations falls back to the dashboard from a page addressing a record" do
    @other.memberships.create!(user: @user, role: :member)

    teammate = @organization.memberships.create!(user: users(:two), role: :member)

    get edit_organization_membership_url(@organization, teammate)

    assert_select "turbo-frame[id^='organization_switcher_']" do |frames|
      frames.each { |frame| assert_not_includes frame["src"], teammate.to_param }
    end
    load_switcher

    assert_select "a[href=?]", organization_dashboard_path(@other)
  end

  test "the account menu rechecks memberships when opened" do
    membership = @other.memberships.create!(user: @user, role: :member)

    get user_url
    membership.update!(deactivated_at: Time.current)
    load_switcher

    assert_select "a[href=?]", organization_dashboard_path(@organization)
    assert_no_match @other.name, response.body
  end

  private

  def load_switcher
    assert_response :success
    frame = assert_select("turbo-frame[id^='organization_switcher_'][loading=lazy]").first

    assert_no_match @other.name, response.body
    get frame["src"], headers: { "Turbo-Frame" => frame["id"] }

    assert_response :success
    assert_select "turbo-frame[id=?]", frame["id"]
  end
end
