# frozen_string_literal: true

require "test_helper"

class ClipboardHelperTest < ActionView::TestCase
  test "clipboard_data provides the canonical controller values" do
    assert_equal(
      {
        controller: "clipboard",
        clipboard_success_content_value: "✓",
        clipboard_success_message_value: I18n.t("shared.actions.copied"),
        clipboard_failure_content_value: I18n.t("shared.actions.copy_failed")
      },
      clipboard_data
    )
  end

  test "clipboard_data keeps the supported view-specific overrides" do
    assert_equal(
      {
        controller: "clipboard",
        clipboard_success_content_value: "Done",
        clipboard_success_message_value: I18n.t("shared.actions.copied"),
        clipboard_failure_content_value: I18n.t("shared.actions.copy_failed")
      },
      clipboard_data(success_content: "Done")
    )
  end
end
