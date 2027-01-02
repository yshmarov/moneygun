# frozen_string_literal: true

require "test_helper"

class Admin::ResourcePolicyTest < ActiveSupport::TestCase
  setup do
    @admin = users(:one)
    enable_two_factor(@admin)
  end

  test "an admin with two-factor reaches records and associations" do
    policy = Admin::ResourcePolicy.new(@admin, organizations(:one))

    assert_predicate policy, :show?
    assert_predicate policy, :view_memberships?
    assert_predicate policy, :upload_logo?
    assert_predicate policy, :view_pay_subscriptions?
    assert_equal Organization.count, Admin::ResourcePolicy::Scope.new(@admin, Organization).resolve.count
  end

  test "a banned admin and a non-admin reach nothing" do
    @admin.ban!

    [@admin, users(:two)].each do |user|
      assert_not Admin::ResourcePolicy.new(user, organizations(:one)).show?
      assert_empty Admin::ResourcePolicy::Scope.new(user, Organization).resolve
    end
  end

  test "every association a resource shows has a rule, so none disappears with the paid add-ons" do
    associations = Avo::Resources::ResourceManager.fetch_resources.flat_map do |resource|
      Rails.root.glob("app/avo/resources/#{resource.name.demodulize.underscore}.rb").flat_map { it.read.scan(/field :(\w+), as: :has_(?:many|one)/).flatten }
    end

    assert_not_empty associations
    assert_empty(associations.uniq.reject { Admin::ResourcePolicy.method_defined?(:"view_#{it}?") })
  end

  test "a banned admin and a non-admin cannot use an AI connection to the panel" do
    requires_avo_pro
    @admin.ban!

    [@admin, users(:two)].each do |user|
      assert_not Avo::McpServer::ConnectionPolicy.new(user, Avo::McpServer::Connection).use?
    end
  end
end
