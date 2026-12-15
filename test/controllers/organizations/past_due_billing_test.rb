# frozen_string_literal: true

require "test_helper"

class Organizations::PastDueBillingTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @organization.set_payment_processor :fake_processor, allow_fake: true
    @organization.payment_processor.subscribe(plan: "fake").update!(status: "past_due")
    Organizations::SubscriptionsController.any_instance.stubs(:require_billing_enabled)
    Organizations::SubscriptionsController.any_instance.stubs(:sync_subscriptions)
    sign_in users(:one)
  end

  test "billing page shows a past due plan with an update payment method button" do
    get organization_subscriptions_url(@organization)

    assert_response :success
    assert_select "span", I18n.t("organizations.subscriptions.plan.past_due")
    assert_select "button", I18n.t("organizations.subscriptions.plan.update_payment_method")
    assert_select "p", text: I18n.t("shared.past_due_banner.title"), count: 0
  end

  test "banner asks admins to update their payment method on other pages" do
    get organization_dashboard_url(@organization)

    assert_response :success
    assert_select "p", I18n.t("shared.past_due_banner.title")
    assert_select "form[action=?]", organization_subscriptions_billing_portal_path(@organization)
  end

  test "banner is hidden from members who cannot manage billing" do
    user = users(:two)
    @organization.memberships.create!(user:, role: "member")
    sign_in user

    get organization_dashboard_url(@organization)

    assert_select "p", text: I18n.t("shared.past_due_banner.title"), count: 0
  end

  test "checkout sends a past due organization to billing instead of a second subscription" do
    StripePrice.expects(:find).never

    get organization_subscriptions_checkout_path(@organization, price_id: "price_test_123")

    assert_redirected_to organization_subscriptions_url(@organization)
  end

  test "checkout refuses a price that is not on offer" do
    @organization.payment_processor.subscriptions.destroy_all
    StripePrice.stubs(:all).returns([])
    Stripe::Price.expects(:retrieve).never

    get organization_subscriptions_checkout_path(@organization, price_id: "price_archived")

    assert_redirected_to organization_subscriptions_url(@organization)
  end
end
