# frozen_string_literal: true

require "test_helper"

class PageTitleComponentTest < ViewComponent::TestCase
  def test_back_chevron_points_at_the_parent_and_is_labelled
    render_inline(PageTitleComponent.new("Edit organization", back_to: "/organizations/abc"))

    assert_selector "a[href='/organizations/abc'][aria-label='#{I18n.t('shared.navigation.back')}']"
  end

  def test_top_level_pages_hide_the_chevron_where_the_sidebar_shows
    render_inline(PageTitleComponent.new("Reports", back_to: "/dashboard", top_level: true))

    assert_selector "a.lg\\:hidden[href='/dashboard']"

    render_inline(PageTitleComponent.new("Edit organization", back_to: "/organizations/abc"))

    assert_no_selector "a.lg\\:hidden"
  end

  def test_omitting_back_to_renders_no_chevron
    render_inline(PageTitleComponent.new("Backup codes"))

    assert_no_selector "a"
    assert_selector "h1", text: "Backup codes"
  end

  def test_trail_becomes_the_page_heading
    render_inline(PageTitleComponent.new("Reports"))

    assert_selector "nav h1", text: "Reports"
  end

  def test_heading_false_keeps_the_trail_out_of_the_document_outline
    render_inline(PageTitleComponent.new("Report received", heading: false))

    assert_no_selector "h1"
    assert_text "Report received"
  end

  def test_intermediate_trail_item_links_and_last_one_does_not
    render_inline(PageTitleComponent.new(["Reports", "/reports"], "WB-2026-ABCD"))

    assert_selector "a[href='/reports']", text: "Reports"
    assert_selector "[aria-current='page']", text: "WB-2026-ABCD"
  end

  def test_block_content_renders_beside_the_trail
    render_inline(PageTitleComponent.new("WB-2026-ABCD", back_to: "/reports")) do
      "<button>Copy</button>".html_safe
    end

    assert_selector "button", text: "Copy"
  end

  def test_renders_a_bare_chevron_when_the_page_supplies_its_own_heading
    render_inline(PageTitleComponent.new(back_to: "/dashboard"))

    assert_selector "a[href='/dashboard']"
    assert_no_selector "nav"
  end
end
