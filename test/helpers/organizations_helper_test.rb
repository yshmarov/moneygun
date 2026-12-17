# frozen_string_literal: true

require "test_helper"

class OrganizationsHelperTest < ActionView::TestCase
  include AvatarHelper

  setup do
    @organization = organizations(:one)
    @organization.logo.attach(io: Rails.root.join("test/fixtures/files/avo-logo.png").open, filename: "logo.png", content_type: "image/png")
  end

  test "an organization logo loads lazily when the caller says so" do
    render html: organization_avatar(@organization, loading: "lazy")

    assert_dom "img[loading=lazy]"
  end

  test "an organization logo loads eagerly by default" do
    render html: organization_avatar(@organization)

    assert_dom "img:not([loading])"
  end
end
