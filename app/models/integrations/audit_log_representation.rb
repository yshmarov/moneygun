# frozen_string_literal: true

# Who did what and when, never the change details: audit metadata holds
# snapshots of emails, IP addresses and field values.
module Integrations::AuditLogRepresentation
  SUBJECT_TYPES = {
    "ProjectManagement::Project" => "project", "Project" => "project", "Organization" => "organization", "Membership" => "membership", "Invitation" => "invitation",
    "Organization::AccessToken" => "organization_token", "User::AccessToken" => "personal_token", "DataExport" => "data_export", "WebhookEndpoint" => "webhook"
  }.freeze

  def self.call(log)
    {
      id: log.to_param,
      action: log.action,
      actor: { kind: log.actor_kind, name: actor_name(log), membership_id: (log.actor.to_param if log.actor_type == "Membership") },
      subject: log.subject_id && { type: SUBJECT_TYPES.fetch(log.subject_type, "other"), id: AuditLog.encode_id(log.subject_id) },
      created_at: log.created_at.utc.iso8601
    }
  end

  def self.actor_name(log)
    return log.actor.display_name if log.actor.is_a?(Membership)

    log.actor_user&.name.presence || log.metadata["actor_name"].presence
  end
end
