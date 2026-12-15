# frozen_string_literal: true

require "test_helper"

class ProjectManagement::Project::EventsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @organization = organizations(:one)
    @endpoint = @organization.webhook_endpoints.create!(name: "Receiver", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    @project = project_management_projects(:one)
  end

  test "creating a project records project.created with a snapshot that needs no host" do
    Rails.application.routes.url_helpers.expects(:organization_project_management_project_url).never
    project = @organization.project_management_projects.create!(name: "Launch", membership: memberships(:one), tags: %w[a b], due_date: Date.new(2027, 1, 29))
    event = @organization.integration_events.sole

    assert_equal "project.created", event.event_type
    assert_equal ProjectManagement::ProjectRepresentation.snapshot(project).deep_stringify_keys, event.data
    assert_equal project.to_param, event.data["id"]
    assert_not_includes event.data.keys, "url"
    assert_not_includes event.data.keys, "web_url"
  end

  test "an event is persisted in the project's transaction and queued after commit" do
    assert_enqueued_with job: Integrations::DispatchJob do
      @organization.project_management_projects.create!(name: "Queued", membership: memberships(:one))
    end
    assert_no_difference "IntegrationEvent.count" do
      assert_no_enqueued_jobs only: Integrations::DispatchJob do
        ProjectManagement::Project.transaction do
          @organization.project_management_projects.create!(name: "Rolled back", membership: memberships(:one))
          raise ActiveRecord::Rollback
        end
      end
    end
  end

  test "changing a field in the snapshot records project.updated, and nothing else does" do
    assert_difference "IntegrationEvent.count", 1 do
      @project.update!(status: "in_progress")
    end
    event = @organization.integration_events.order(:id).last

    assert_equal "project.updated", event.event_type
    assert_equal "in_progress", event.data["status"]
    assert_no_difference "IntegrationEvent.count" do
      @project.update!(status: "in_progress")
      @project.touch # rubocop:disable Rails/SkipsModelValidations
    end
  end

  test "fields outside the API boundary change without being observable" do
    assert_no_difference "IntegrationEvent.count" do
      @project.update!(budget: 100, price: 5, cost: 2, secret_token: "s3cret", contact_email: "a@example.test", website_url: "https://example.test",
                       phone_number: "555", color: "#fff", search_keywords: "k", scheduled_at: Time.current, start_time: "10:00")
      @project.update!(body: "Rich text change")
      @project.document.attach(io: StringIO.new("%PDF-1.4 file"), filename: "brief.pdf", content_type: "application/pdf")
      @project.attachments.attach(io: StringIO.new("note"), filename: "note.txt", content_type: "text/plain")
    end
  end

  test "a change to a snapshot field and a hidden field together records only the snapshot" do
    @project.update!(name: "Renamed", secret_token: "s3cret", budget: 10)
    event = @organization.integration_events.sole

    assert_equal "Renamed", event.data["name"]
    assert_not_includes event.payload, "s3cret"
    assert_not_includes event.data.keys, "secret_token"
  end

  test "every field of the snapshot is watched for changes" do
    reported = ProjectManagement::ProjectRepresentation.snapshot(@project).keys.map(&:to_s)
    bookkeeping = %w[id organization_id created_at updated_at]

    assert_equal reported.sort, (ProjectManagement::Project::Events::SNAPSHOT_ATTRIBUTES + bookkeeping).sort
  end

  test "deleting a project records project.deleted, which outlives the project" do
    snapshot = ProjectManagement::ProjectRepresentation.snapshot(@project).deep_stringify_keys
    @project.destroy!
    event = @organization.integration_events.sole

    assert_equal "project.deleted", event.event_type
    assert_equal snapshot, event.data
    assert_not ProjectManagement::Project.exists?(@project.id)
    assert_difference -> { event.webhook_deliveries.count }, 1 do
      event.dispatch!
    end
  end

  test "an organization without an enabled endpoint, or a blocked one, records nothing" do
    @endpoint.update!(enabled: false)

    assert_no_difference "IntegrationEvent.count" do
      @project.update!(name: "Quiet")
    end
    @endpoint.update!(enabled: true)
    Flipper.enable(:integrations_blocked, @organization)

    assert_no_difference "IntegrationEvent.count" do
      @project.update!(name: "Blocked")
    end
  ensure
    Flipper.disable(:integrations_blocked)
  end

  test "endpoints receive only the event types they chose and only their own organization's events" do
    chosen = @organization.webhook_endpoints.create!(name: "Deletions", url: "https://receiver.example/gone", events: ["project.deleted"])
    other = organizations(:two).webhook_endpoints.create!(name: "Other tenant", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    @project.update!(name: "Changed")
    @organization.integration_events.sole.dispatch!

    assert_equal [@endpoint.id], WebhookDelivery.pluck(:webhook_endpoint_id)
    assert_empty chosen.webhook_deliveries
    assert_empty other.webhook_deliveries
  end

  test "deleting an organization removes its projects, endpoints and events without recording or failing" do
    organization = organizations(:three)
    membership = organization.memberships.first || organization.memberships.create!(user: users(:three), role: "admin")
    endpoint = organization.webhook_endpoints.create!(name: "Receiver", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    organization.project_management_projects.create!(name: "Doomed", membership:)
    event = organization.integration_events.create!(event_type: "webhook.test", data: {}, dispatched_at: Time.current)
    event.webhook_deliveries.create!(webhook_endpoint: endpoint, generation: 1, next_attempt_at: Time.current)
    clear_enqueued_jobs

    assert_no_enqueued_jobs only: Integrations::DispatchJob do
      assert organization.erase!
      organization.reload.destroy!
    end
    assert_not Organization.exists?(organization.id)
    assert_not IntegrationEvent.exists?(organization_id: organization.id)
    assert_not WebhookEndpoint.exists?(organization_id: organization.id)
    assert_empty WebhookDelivery.where(integration_event_id: event.id)
  end

  test "a hard delete of an organization that is still active emits nothing for its projects" do
    organization = organizations(:three)
    membership = organization.memberships.first || organization.memberships.create!(user: users(:three), role: "admin")
    organization.webhook_endpoints.create!(name: "Receiver", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    organization.project_management_projects.create!(name: "Doomed", membership:)
    clear_enqueued_jobs

    assert_no_enqueued_jobs only: Integrations::DispatchJob do
      organization.destroy!
    end
    assert_not IntegrationEvent.exists?(organization_id: organization.id)
  end

  test "deleting a project on its own while its organization stays records project.deleted" do
    assert_enqueued_with job: Integrations::DispatchJob do
      @project.destroy!
    end
  end

  test "a project no member created is reported like any other, with no current user or request" do
    Current.reset
    project = @organization.project_management_projects.create!(name: "Imported")
    project.update!(status: "completed")
    project.destroy!

    assert_nil project.membership
    assert_equal WebhookEndpoint::EVENTS, @organization.integration_events.order(:id).last(3).map(&:event_type)
  end

  test "receiver URLs, signing secrets and event snapshots are ciphertext at rest" do
    url = "https://receiver.example/private-key?token=receiver-credential"
    @endpoint.update!(url:)
    @project.update!(name: "Confidential launch name")
    stored = WebhookEndpoint.connection.select_one("SELECT url, secret FROM webhook_endpoints WHERE id = #{@endpoint.id}")
    data = IntegrationEvent.connection.select_value("SELECT data::text FROM integration_events WHERE id = #{@organization.integration_events.sole.id}")

    assert_not_includes stored.fetch("url"), "receiver-credential"
    assert_not_includes stored.fetch("secret"), @endpoint.secret
    assert_not_includes data, "Confidential launch name"
    assert_equal url, @endpoint.reload.url
  end

  test "dispatching twice yields one delivery, and an endpoint created later gets none" do
    @project.update!(name: "Once")
    event = @organization.integration_events.sole
    2.times { event.dispatch! }

    assert_equal 1, event.webhook_deliveries.count
    late = @organization.webhook_endpoints.create!(name: "Late", url: "https://receiver.example/late", events: WebhookEndpoint::EVENTS)
    event.update_columns(dispatched_at: nil, created_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations
    late.update_columns(created_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    event.dispatch!

    assert_empty late.webhook_deliveries
  end

  test "a queue outage does not fail the project write" do
    Integrations::DispatchJob.stubs(:perform_later).raises(RuntimeError, "queue unavailable")

    assert_nothing_raised { @project.update!(name: "Still saved") }
    assert_equal "Still saved", @project.reload.name
    assert_equal 1, @organization.integration_events.count
  end

  test "a soft-deleted organization neither records nor delivers" do
    @project.update!(name: "Before")
    event = @organization.integration_events.sole
    @organization.update_columns(deleted_at: Time.current) # rubocop:disable Rails/SkipsModelValidations

    assert_no_difference "IntegrationEvent.count" do
      @project.reload.update!(name: "After")
    end
    event.dispatch!

    assert_empty event.webhook_deliveries
  end
end
