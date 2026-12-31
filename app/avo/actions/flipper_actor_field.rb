# frozen_string_literal: true

module Avo::Actions::FlipperActorField
  FORMAT = /\A(User|Organization);\d+\z/

  def fields
    field :actor, as: :text, required: true, help: "Organization;12 or User;5, the record's Flipper id."
  end

  private

  def flipper_actor(fields)
    id = fields[:actor].to_s.strip
    return Flipper::Actor.new(id) if id.match?(FORMAT)

    error "Give the actor as Organization;12 or User;5."
    nil
  end
end
