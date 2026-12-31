# frozen_string_literal: true

require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "empty_state falls back to generic copy" do
    render html: empty_state(icon: "svg/bell.svg")

    assert_dom "p", text: I18n.t("shared.empty_state.title")
    assert_dom "p", text: I18n.t("shared.empty_state.subtitle")
  end

  test "empty_state title is not a heading" do
    render html: empty_state(icon: "svg/bell.svg", title: "No items found", subtitle: nil)

    assert_dom "p", text: "No items found"
    assert_dom "h1, h2, h3, h4, h5, h6", count: 0
    assert_no_match I18n.t("shared.empty_state.subtitle"), rendered
  end

  # blank-slate.css keys off this attribute to hide the empty state when the
  # preceding .list has rows.
  test "empty_state carries the blank-slate hook and its icon" do
    render html: empty_state(icon: "svg/bell.svg")

    assert_dom "[data-blank-slate] span.icon.icon--bell"
  end

  test "empty_state renders block content" do
    render html: empty_state(icon: "svg/bell.svg") { "Custom action button" }

    assert_dom "[data-blank-slate]", text: /Custom action button/
  end

  test "empty_state requires an icon" do
    assert_raises(ArgumentError) { empty_state }
  end

  test "the account page links every tool the admin sidebar does" do
    assert_empty Admin::Tools::LINKS.values - admin_links.pluck(:path)
  end
end
