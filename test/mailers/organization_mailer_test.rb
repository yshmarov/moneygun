# frozen_string_literal: true

require "test_helper"

class OrganizationMailerTest < ActionMailer::TestCase
  test "ownership transfer email names the organization" do
    organization = organizations(:one)
    mail = OrganizationMailer.ownership_transferred(users(:two), organization)

    assert_equal [users(:two).email], mail.to
    assert_equal "You are now the owner of #{organization.name}", mail.subject
    assert_includes mail.body.encoded, organization.name
  end
end
