# frozen_string_literal: true

class Avo::Actions::EnableFlipperFeatureForActor < Avo::BaseAction
  include Avo::Actions::FlipperActorField

  self.name = "Enable for actor"
  self.message = "Turn the flag(s) on for one user or organization."
  self.confirm_button_label = "Enable"

  def handle(query:, fields:, **)
    actor = flipper_actor(fields) or return
    query.each { Flipper.enable_actor(it.key, actor) }

    succeed "Enabled #{query.map(&:key).to_sentence} for #{actor.flipper_id}."
  end
end
