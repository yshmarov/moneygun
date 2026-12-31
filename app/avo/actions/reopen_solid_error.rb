# frozen_string_literal: true

class Avo::Actions::ReopenSolidError < Avo::BaseAction
  self.name = "Reopen"
  self.message = "Mark the error(s) unresolved again."
  self.confirm_button_label = "Reopen"

  def handle(query:, **)
    resolved = query.select(&:resolved?)
    resolved.each { it.update!(resolved_at: nil) }

    succeed "Reopened #{resolved.size} error(s)."
  end
end
