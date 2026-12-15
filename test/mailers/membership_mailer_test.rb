# frozen_string_literal: true

require "test_helper"

class MembershipMailerTest < ActionMailer::TestCase
  test "deactivation_refused names the member and says what to fix" do
    organization = organizations(:one)
    membership = organization.memberships.create!(user: users(:two), role: "admin")

    email = MembershipMailer.with(recipient: organization.owner, organization: organization, membership: membership, reasons: %w[owner]).deactivation_refused
    body = email.body.decoded

    assert_equal [organization.owner.email], email.to
    assert_equal I18n.t("membership_mailer.deactivation_refused.subject", name: membership.display_name, organization_name: organization.name), email.subject
    assert_includes body, users(:two).email
    assert_includes body, I18n.t("errors.models.membership.attributes.base.cannot_deactivate_owner")
  end

  test "provisioned sends the member to sign-in, never a sign-in link of its own" do
    organization = organizations(:one)

    email = MembershipMailer.with(recipient: users(:two), organization: organization).provisioned

    assert_equal [users(:two).email], email.to
    assert_includes email.body.decoded, "http://example.com/session/new"
    assert_not_includes email.body.decoded, "magic_link"
  end
end
