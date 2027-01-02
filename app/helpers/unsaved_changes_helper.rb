# frozen_string_literal: true

# Warns before a changed form is closed or left. Modals get this from shared/_modal,
# so only a form on its own page needs to add it.
module UnsavedChangesHelper
  UNSAVED_CHANGES_ACTIONS = %w[
    input->unsaved-changes#markDirty
    change->unsaved-changes#markDirty
    beforeunload@window->unsaved-changes#beforeUnload
    turbo:before-visit@document->unsaved-changes#beforeVisit
    click@document->unsaved-changes#beforeFrameNavigation:capture
    turbo:submit-start->unsaved-changes#submitStart
    turbo:submit-end->unsaved-changes#submitEnd
  ].freeze

  def unsaved_changes_data(actions: [])
    {
      controller: "unsaved-changes",
      action: (UNSAVED_CHANGES_ACTIONS + actions).join(" "),
      unsaved_changes_dirty_value: response.status == 422,
      unsaved_changes_message_value: t("shared.forms.unsaved_changes")
    }
  end
end
