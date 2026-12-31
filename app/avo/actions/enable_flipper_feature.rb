# frozen_string_literal: true

class Avo::Actions::EnableFlipperFeature < Avo::BaseAction
  self.name = "Enable for everyone"
  self.message = "Turn the flag(s) on for every user and organization. Read the description first: for a kill switch, on stops it for everyone."
  self.confirm_button_label = "Enable"

  def handle(query:, **)
    query.each { Flipper.enable(it.key) }

    succeed "Enabled #{query.map(&:key).to_sentence} for everyone."
  end
end
