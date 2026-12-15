# frozen_string_literal: true

# Records project.created, project.updated and project.deleted as integration
# events, from the model and inside the transaction that changed the project, so a
# browser, the API, a console session and anything added later all emit them, and
# no event exists for a change that rolled back.
#
# An event is only recorded while the organization has an enabled endpoint, and a
# project.updated only when something its snapshot reports changed: files, secrets,
# money and contact fields are outside the API boundary, so changing only one of
# those must not be observable through a webhook either.
module ProjectManagement::Project::Events
  extend ActiveSupport::Concern

  # The writable fields in ProjectManagement::ProjectRepresentation.snapshot.
  SNAPSHOT_ATTRIBUTES = %w[name description status priority category is_active start_date due_date completion_percentage tags].freeze

  included do
    after_create { capture_integration_event("project.created") }
    after_update { capture_integration_event("project.updated") if saved_changes.keys.intersect?(SNAPSHOT_ATTRIBUTES) }
    after_destroy { capture_integration_event("project.deleted") unless organization_being_deleted? }
  end

  private

  # Deleting an organization removes its projects one by one. Nobody receives
  # those events: the endpoints go with the organization.
  def organization_being_deleted?
    destroyed_by_association&.active_record == Organization
  end

  def capture_integration_event(type)
    return unless Integrations.delivering?(organization)

    organization.integration_events.create!(owner: organization, event_type: type, data: ProjectManagement::ProjectRepresentation.snapshot(self))
  end
end
