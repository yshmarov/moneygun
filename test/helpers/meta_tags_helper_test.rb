# frozen_string_literal: true

require "test_helper"

class MetaTagsHelperTest < ActionView::TestCase
  test "a title with an apostrophe is escaped once" do
    site_name = Rails.application.config_for(:settings).dig(:site, :name)
    content_for(:title, "Confirm it's you")

    assert_includes meta_tags, "<title>Confirm it&#39;s you - #{site_name}</title>"
    assert_includes meta_tags, %(property="og:title" content="Confirm it&#39;s you - #{site_name}")
  end
end
