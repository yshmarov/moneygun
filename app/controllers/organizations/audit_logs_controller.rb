# frozen_string_literal: true

class Organizations::AuditLogsController < Organizations::BaseController
  allow_api_access :index, scope: "audit_log:read"

  def index
    authorize_api AuditLog
    return render_api_audit_logs(@organization.audit_logs) if Current.access_token

    @pagy, @audit_logs = pagy(@organization.audit_logs.includes(:actor, :subject).recent)
    AuditLog.preload_actor_users(@audit_logs)
  end
end
