# frozen_string_literal: true

require "test_helper"

class Avo::MembershipsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin users(:one)
  end

  test "membership opened from its organization renders the organization breadcrumb" do
    membership = memberships(:one)

    get "/admin/avo/resources/memberships/#{membership.id}",
        params: { via_resource_class: "Avo::Resources::Organization", via_record_id: membership.organization_id }

    assert_response :success
  end
end
