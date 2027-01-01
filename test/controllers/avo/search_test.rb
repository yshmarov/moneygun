# frozen_string_literal: true

require "test_helper"

# Runs every resource's search query itself, so a broken one shows without the paid add-ons too.
class Avo::SearchTest < ActiveSupport::TestCase
  test "every searchable resource can run its query" do
    Rails.autoloaders.main.eager_load_dir(Rails.root.join("app/avo/resources").to_s)
    searchable = Avo::BaseResource.descendants.select { it.search.present? && it.search[:query] }

    assert_includes searchable, Avo::Resources::PayCharge
    searchable.each do |resource|
      query = resource.model_class.all
      result = Avo::ExecutionContext.new(target: resource.search[:query], query:, q: "zz-no-match", params: { q: "zz-no-match" }).handle

      assert_empty result.to_a, resource.name
    end
  end

  test "a charge and its customer are found by part of their Stripe ID" do
    customer = organizations(:one).set_payment_processor(:fake_processor, allow_fake: true)
    charge = customer.charge(1000)

    { Avo::Resources::PayCharge => charge, Avo::Resources::PayCustomer => customer }.each do |resource, record|
      q = record.processor_id[2..]
      found = Avo::ExecutionContext.new(target: resource.search[:query], query: resource.model_class.all, q:, params: { q: }).handle

      assert_includes found, record
    end
  end
end
