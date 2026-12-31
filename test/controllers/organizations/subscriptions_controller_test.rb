# frozen_string_literal: true

require "test_helper"

class Organizations::SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @user = users(:one)
    sign_in @user
  end

  test "#index" do
    require_stripe_key
    get organization_subscriptions_url(@organization)
    assert_response :success
  end

  test "#index can be accessed only by current organization admins" do
    require_stripe_key
    user = users(:two)
    @organization.memberships.create!(user:, role: "member")
    sign_in user
    get organization_dashboard_url(@organization)
    assert_response :success

    get organization_subscriptions_url(@organization)
    assert_response :redirect
  end

  test "#checkout" do
    require_stripe_key
    price = StripePrice.first
    skip "No prices in Stripe, run stripe:setup" unless price
    get organization_subscriptions_checkout_path(@organization, price_id: price.id)
    assert_match %r{\Ahttps://checkout.stripe.com/c/pay/cs_test_}, response.redirect_url
  end

  test "#index offers the plans, with the yearly price per month and what it saves" do
    price = ->(id, amount, interval) { StripePrice.new(id: id, unit_amount: amount, currency: "usd", interval: interval, product_id: "prod", active: true, nickname: nil) }
    StripePrice.stubs(configured?: true, all: [price.call("yearly", 99_900, "year"), price.call("monthly", 9_900, "month")])

    get organization_subscriptions_url(@organization)

    assert_response :success
    assert_select "a[href=?]", organization_subscriptions_checkout_path(@organization, price_id: "yearly")
    assert_match "$83.25", response.body
    assert_match I18n.t("organizations.subscriptions.pricing.save_amount", amount: "$189"), response.body
  end

  test "#index sends people back to the organization while billing is not set up" do
    StripePrice.stubs(:configured?).returns(false)

    get organization_subscriptions_url(@organization)

    assert_redirected_to organization_url(@organization)
  end

  private

  def require_stripe_key
    skip "Stripe credentials not configured" if Pay::Stripe.private_key.blank?
  end
end
