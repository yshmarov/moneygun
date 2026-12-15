# frozen_string_literal: true

require "test_helper"

class AuditLogTest < ActiveSupport::TestCase
  test "records extensible namespaced actions with actor and request snapshots" do
    membership = memberships(:one)
    Current.request_context = { request_id: "request-1", ip_address: "127.0.0.1", user_agent: "test" }

    log = AuditLog.log!(organization: membership.organization, actor: membership,
                        action: "project.archived", actor_kind: "member", mini_app: "projects")

    assert_equal "project.archived", log.action
    assert_equal membership.user.email, log.metadata["actor_email"]
    assert_equal "request-1", log.metadata.dig("request", "request_id")
  end

  test "rejects unnamespaced and malformed actions" do
    log = AuditLog.new(organization: organizations(:one), action: "bad action", actor_kind: "system")
    assert_not log.valid?
  end

  test "is append-only through models and direct SQL updates" do
    log = AuditLog.log!(organization: organizations(:one), action: "organization.updated", actor_kind: "system")

    assert_raises(ActiveRecord::ReadOnlyRecord) { log.update!(action: "organization.deleted") }
    assert_raises(ActiveRecord::StatementInvalid) do
      AuditLog.where(id: log.id).update_all(action: "organization.deleted") # rubocop:disable Rails/SkipsModelValidations
    end
  end

  test "an entry written before its subject's class was renamed still finds the record" do
    project = project_management_projects(:one)
    log = AuditLog.log!(organization: organizations(:one), subject: project, action: "project_management.project.updated", actor_kind: "system")
    renamed = AuditLog.create!(log.attributes.except("id").merge("subject_type" => "Project"))

    assert_equal "ProjectManagement::Project", log.subject_type
    assert_equal project, AuditLog.find(renamed.id).subject
    assert_equal [project, project], AuditLog.where(id: [log.id, renamed.id]).includes(:subject).map(&:subject)
    assert_equal(%w[project project], [log, renamed].map { Integrations::AuditLogRepresentation.call(it)[:subject][:type] })
  end

  test "membership removal nullifies the actor while preserving its snapshot" do
    membership = organizations(:one).memberships.create!(user: users(:unassociated))
    log = AuditLog.log!(organization: membership.organization, actor: membership, action: "project.archived", actor_kind: "member")

    membership.destroy!

    assert_nil log.reload.actor
    assert_equal users(:unassociated).email, log.metadata["actor_email"]
  end
end
