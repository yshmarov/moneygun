# frozen_string_literal: true

require "test_helper"

# Avo loads each has_many panel in its own request, so a record page answers 200
# while a panel on it is broken.
class Avo::AssociationPanelsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin
    customer = organizations(:one).set_payment_processor(:fake_processor, allow_fake: true)
    @subscription = customer.subscribe(name: "default", plan: "pro")
    customer.charge(1000)
  end

  test "every panel on an organization loads" do
    assert_panels_load "/admin/avo/resources/organizations/#{organizations(:one).to_param}",
                       %w[pay_subscriptions pay_customers pay_charges memberships users]
  end

  test "every panel on a user loads" do
    assert_panels_load "/admin/avo/resources/users/#{users(:one).to_param}",
                       %w[memberships organizations owned_organizations referrals]
  end

  test "every panel on a subscription loads" do
    assert_panels_load "/admin/avo/resources/pay_subscriptions/#{@subscription.to_param}", %w[charges]
  end

  private

  def assert_panels_load(path, names)
    get path
    assert_response :success
    sources = css_select("turbo-frame[src]").pluck("src")

    names.each do |name|
      source = sources.find { |src| src.start_with?("#{path}/#{name}?") }
      assert source, "#{path} has no #{name} panel"
      get source
      assert_response :success, "the #{name} panel did not load"
    end
  end
end
