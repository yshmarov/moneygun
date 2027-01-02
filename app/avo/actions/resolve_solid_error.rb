# frozen_string_literal: true

class Avo::Actions::ResolveSolidError < Avo::BaseAction
  self.name = "Resolve"
  self.message = "Mark the error(s) resolved. A new occurrence reopens one."
  self.confirm_button_label = "Resolve"

  def handle(query:, **)
    unresolved = query.reject(&:resolved?)
    unresolved.each { it.update!(resolved_at: Time.current) }

    succeed "Resolved #{unresolved.size} error(s)."
  end
end
