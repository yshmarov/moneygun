# frozen_string_literal: true

require "test_helper"

class MetaTagsHelperTest < ActionView::TestCase
  # The Authentication concern defines it on controllers.
  def current_user = Current.user

  test "a title with an apostrophe is escaped once, with and without a notification count" do
    site_name = Rails.application.config_for(:settings).dig(:site, :name)
    content_for(:title, "Confirm it's you")

    assert_includes meta_tags, "<title>Confirm it&#39;s you - #{site_name}</title>"
    assert_includes meta_tags, %(property="og:title" content="Confirm it&#39;s you - #{site_name}")

    Current.user = users(:one)
    Current.user.define_singleton_method(:unseen_notifications_count) { 2 }

    assert_includes meta_tags, "<title>(2) Confirm it&#39;s you - #{site_name}</title>"
  ensure
    Current.user = nil
  end
end
