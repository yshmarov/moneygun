# frozen_string_literal: true

class Avo::Actions::DisableFlipperFeature < Avo::BaseAction
  self.name = "Disable for everyone"
  self.message = "Turn the flag(s) off for everyone, including the actors it was on for."
  self.confirm_button_label = "Disable"

  def handle(query:, **)
    query.each { Flipper.disable(it.key) }

    succeed "Disabled #{query.map(&:key).to_sentence} for everyone."
  end
end
