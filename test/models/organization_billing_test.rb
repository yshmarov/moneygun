# frozen_string_literal: true

require "test_helper"

class OrganizationBillingTest < ActiveSupport::TestCase
  setup do
    @organization = organizations(:one)
    @organization.set_payment_processor :fake_processor, allow_fake: true
  end

  test "past due subscription keeps access while Stripe retries" do
    @organization.payment_processor.subscribe(plan: "fake").update!(status: "past_due")

    assert_predicate @organization, :past_due?
    assert_predicate @organization, :subscribed?
    assert_predicate @organization, :has_access?
    assert_includes Organization.with_access, @organization
  end

  test "canceled subscription loses access" do
    @organization.payment_processor.subscribe(plan: "fake").update!(status: "canceled", ends_at: 1.day.ago)

    assert_not @organization.past_due?
    assert_not @organization.has_access?
    assert_not_includes Organization.with_access, @organization
  end

  test "an organization without a payment processor is not subscribed" do
    organization = organizations(:two)

    assert_not organization.subscribed?
    assert_not organization.past_due?
  end
end
