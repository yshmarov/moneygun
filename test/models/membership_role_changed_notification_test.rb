# frozen_string_literal: true

require "test_helper"

class MembershipRoleChangedNotificationTest < ActiveSupport::TestCase
  setup do
    @organization = organizations(:three)
    @user = users(:unassociated)
    @organization.memberships.create!(user: @user, role: "member")
  end

  test "names the new role by its translated label" do
    Membership::RoleChangedNotifier.with(organization: @organization, role: "admin").deliver(@user)
    notification = @user.notifications.last

    assert_includes notification.message, I18n.t("organizations.memberships.roles.admin.label")
    I18n.with_locale(:fr) { assert_includes notification.message, "Administrateur" }
  end
end
