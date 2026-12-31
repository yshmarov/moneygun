# frozen_string_literal: true

require "test_helper"

# The actions on jobs, errors, flags and invitations, which an AI client can run too.
class Avo::InternalToolsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin
  end

  test "an error is resolved and reopened" do
    error = SolidErrors::Error.create!(exception_class: "RuntimeError", message: "boom", severity: "error", fingerprint: "f" * 64)

    run_action "solid_errors", Avo::Actions::ResolveSolidError, error.id

    assert_predicate error.reload, :resolved?
    run_action "solid_errors", Avo::Actions::ReopenSolidError, error.id

    assert_not error.reload.resolved?
  end

  test "a discarded job goes back to the queue, and a finished one is left alone" do
    discarded = good_job(finished_at: 1.day.ago, error: "RuntimeError: boom")
    # Retrying asks the job's own queue, which the test helper swaps for its own.
    ApplicationJob.stubs(:queue_adapter).returns(GoodJob::Adapter.new(execution_mode: :external))
    run_action "good_jobs", Avo::Actions::RetryGoodJob, discarded.id

    assert_nil discarded.reload.finished_at
    finished = good_job(finished_at: 1.day.ago)
    run_action "good_jobs", Avo::Actions::DiscardGoodJob, finished.id

    assert_nil finished.reload.error
  end

  test "job arguments are never shown, since they can carry a message or a token" do
    job = good_job(serialized_params: { "job_class" => "TestJob", "arguments" => ["secret-argument"] })

    get "/admin/avo/resources/good_jobs/#{job.id}"

    assert_response :success
    assert_no_match "secret-argument", response.body
  end

  test "a flag is turned on for one organization, then for everyone, then off" do
    Flipper.instance = Flipper.new(Flipper::Adapters::ActiveRecord.new)
    Flipper.add(:beta)
    flag = Flipper::Adapters::ActiveRecord::Feature.find_by!(key: "beta")
    organization = organizations(:one)

    run_action "flipper_features", Avo::Actions::EnableFlipperFeatureForActor, flag.id, actor: organization.flipper_id

    assert Flipper.enabled?(:beta, organization)
    assert_not Flipper.enabled?(:beta, organizations(:two))
    run_action "flipper_features", Avo::Actions::EnableFlipperFeatureForActor, flag.id, actor: "someone@example.com"
    run_action "flipper_features", Avo::Actions::EnableFlipperFeature, flag.id

    assert Flipper.enabled?(:beta)
    run_action "flipper_features", Avo::Actions::DisableFlipperFeature, flag.id

    assert_not Flipper.enabled?(:beta, organization)
  ensure
    Flipper.instance = nil
  end

  test "an invitation is resent and revoked by id, and its link never reaches the panel" do
    invitation = invitations(:pending)

    get "/admin/avo/resources/invitations"

    assert_response :success
    assert_includes response.body, invitation.email
    assert_no_match invitation.token, response.body

    assert_enqueued_emails(1) { run_action "invitations", Avo::Actions::ResendInvitation, invitation.id }
    run_action "invitations", Avo::Actions::RevokeInvitation, invitation.id

    assert_not Invitation.exists?(invitation.id)
    entry = AuditLog.where(action: "invitation.revoked").sole

    assert_equal ["admin", users(:one)], [entry.actor_kind, entry.actor]
    assert_equal users(:one).id, entry.metadata["actor_user_id"]
  end

  test "users and subscriptions can be filtered" do
    users(:two).ban!
    filters = Avo::Filters::UserFlags

    get "/admin/avo/resources/users", params: { encoded_filters: Avo::Filters::BaseFilter.encode_filters({ filters.to_s => { banned: true } }) }

    assert_response :success
    assert_includes response.body, users(:two).email
    assert_equal [users(:two)], filters.new.apply(nil, User.all, { "banned" => true }).to_a
    assert_equal Pay::Subscription.where(status: %w[active]).to_sql, Avo::Filters::SubscriptionStatus.new.apply(nil, Pay::Subscription.all, %w[active bogus]).to_sql
  end

  private

  def good_job(**attributes)
    id = SecureRandom.uuid
    params = { "job_class" => "ApplicationJob", "job_id" => id, "queue_name" => "default", "arguments" => [], "executions" => 1 }
    GoodJob::Job.create!(id:, active_job_id: id, job_class: "ApplicationJob", queue_name: "default", serialized_params: params, **attributes)
  end

  def run_action(resource, action, id, **fields)
    post "/admin/avo/resources/#{resource}/#{id}/actions",
         params: { action_id: action.to_param, fields: { avo_resource_ids: id.to_s, **fields } },
         headers: { Accept: "text/vnd.turbo-stream.html", Referer: "http://www.example.com/admin/avo/resources/#{resource}" }

    assert_response :success
  end
end
