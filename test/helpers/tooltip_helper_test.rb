# frozen_string_literal: true

require "test_helper"

class TooltipHelperTest < ActionView::TestCase
  test "tooltip_data provides the canonical accessible interactions" do
    assert_equal(
      {
        controller: "tooltip",
        tooltip_content_value: "Why this is disabled",
        action: "mouseenter->tooltip#show mouseleave->tooltip#scheduleHide focusin->tooltip#show focusout->tooltip#scheduleHide"
      },
      tooltip_data("Why this is disabled")
    )
  end

  test "tooltip_data optionally enables touch toggling" do
    assert tooltip_data("More information", touch: true).fetch(:action).end_with?(" touchstart->tooltip#toggle")
  end
end
