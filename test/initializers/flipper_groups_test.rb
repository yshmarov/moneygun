# frozen_string_literal: true

require "test_helper"

class FlipperGroupsTest < ActiveSupport::TestCase
  test "the users group reaches users and not organizations" do
    Flipper.enable_group(:grouped_flag, :users)

    assert Flipper.enabled?(:grouped_flag, users(:one))
    assert_not Flipper.enabled?(:grouped_flag, organizations(:one))
  end

  test "the organizations group reaches organizations and not users" do
    Flipper.enable_group(:grouped_flag, :organizations)

    assert Flipper.enabled?(:grouped_flag, organizations(:one))
    assert_not Flipper.enabled?(:grouped_flag, users(:one))
  end
end
