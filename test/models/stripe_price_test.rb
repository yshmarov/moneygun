# frozen_string_literal: true

require "test_helper"

class StripePriceTest < ActiveSupport::TestCase
  test "configured? follows the key Pay charges with" do
    Pay::Stripe.stubs(:private_key).returns("sk_test_pay")
    assert_predicate StripePrice, :configured?

    Pay::Stripe.stubs(:private_key).returns(nil)
    assert_not StripePrice.configured?
  end

  test "one_time? returns true for one-time prices" do
    price = StripePrice.new(
      id: "price_123",
      unit_amount: 1000,
      currency: "USD",
      interval: "one_time",
      product_id: "prod_123",
      active: true,
      nickname: "One-time"
    )

    assert price.one_time?
    assert_not price.recurring?
  end

  test "recurring? returns true for subscription prices" do
    price = StripePrice.new(
      id: "price_123",
      unit_amount: 1000,
      currency: "USD",
      interval: "month",
      product_id: "prod_123",
      active: true,
      nickname: "Monthly"
    )

    assert price.recurring?
    assert_not price.one_time?
  end

  test "bracket accessor returns attribute values" do
    price = StripePrice.new(
      id: "price_123",
      unit_amount: 1000,
      currency: "USD",
      interval: "month",
      product_id: "prod_123",
      active: true,
      nickname: "Monthly"
    )

    assert_equal "price_123", price[:id]
    assert_equal 1000, price[:unit_amount]
    assert_equal "month", price[:interval]
  end

  test "all leaves out archived prices so they cannot be checked out" do
    StripePrice.clear_cache
    StripePrice.stubs(:configured?).returns(true)
    Rails.application.stubs(:config_for).with(:settings).returns(plan_price_ids: %w[price_old price_new])
    Stripe::Price.stubs(:retrieve).with("price_old").returns(stripe_price("price_old", active: false))
    Stripe::Price.stubs(:retrieve).with("price_new").returns(stripe_price("price_new", active: true))

    assert_equal %w[price_new], StripePrice.all.map(&:id)
  ensure
    StripePrice.clear_cache
  end

  test "find only returns offered prices while lookup still resolves a replaced one" do
    offered = StripePrice.new(id: "price_new", unit_amount: 1000, currency: "USD", interval: "month", product_id: "prod_1", active: true, nickname: nil)
    StripePrice.stubs(:all).returns([offered])
    Stripe::Price.stubs(:retrieve).with("price_old").returns(stripe_price("price_old", active: false))
    StripePrice.stubs(:configured?).returns(true)

    assert_equal offered, StripePrice.find("price_new")
    assert_nil StripePrice.find("price_old")
    assert_equal "price_old", StripePrice.lookup("price_old").id
  end

  private

  def stripe_price(id, active:)
    stub(id:, unit_amount: 1000, currency: "usd", recurring: stub(interval: "month"), product: "prod_1", active:, nickname: nil)
  end
end
