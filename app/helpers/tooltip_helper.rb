# frozen_string_literal: true

module TooltipHelper
  TOOLTIP_ACTIONS = "mouseenter->tooltip#show mouseleave->tooltip#scheduleHide focusin->tooltip#show focusout->tooltip#scheduleHide"

  def tooltip_data(content, touch: false)
    actions = [TOOLTIP_ACTIONS]
    actions << "touchstart->tooltip#toggle" if touch

    {
      controller: "tooltip",
      tooltip_content_value: content,
      action: actions.join(" ")
    }
  end
end
