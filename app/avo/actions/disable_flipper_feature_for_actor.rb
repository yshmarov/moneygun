# frozen_string_literal: true

class Avo::Actions::DisableFlipperFeatureForActor < Avo::BaseAction
  include Avo::Actions::FlipperActorField

  self.name = "Disable for actor"
  self.message = "Remove one user or organization from the flag(s)."
  self.confirm_button_label = "Disable"

  def handle(query:, fields:, **)
    actor = flipper_actor(fields) or return
    query.each { Flipper.disable_actor(it.key, actor) }

    succeed "Disabled #{query.map(&:key).to_sentence} for #{actor.flipper_id}."
  end
end
