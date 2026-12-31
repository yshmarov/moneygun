# frozen_string_literal: true

module ClipboardHelper
  def clipboard_data(success_content: "✓")
    {
      controller: "clipboard",
      clipboard_success_content_value: success_content,
      clipboard_success_message_value: t("shared.actions.copied"),
      clipboard_failure_content_value: t("shared.actions.copy_failed")
    }
  end
end
