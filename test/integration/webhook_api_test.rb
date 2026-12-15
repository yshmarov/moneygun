# frozen_string_literal: true

require "test_helper"

class WebhookApiTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @token = @organization.access_tokens.create!(name: "Provisioning", scopes: %w[webhooks:read webhooks:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "an organization token manages webhooks without a browser session, and sees the secret only when it changes" do
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Slack", url: "https://receiver.example/events", events: ["project.created"] } }, headers: @headers, as: :json

    assert_response :created
    endpoint = @organization.webhook_endpoints.sole
    secret = response.parsed_body.fetch("secret")

    assert_equal endpoint.secret, secret
    get organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_not_includes response.body, secret
    patch organization_webhook_path(@organization, endpoint, format: :json), params: { webhook: { events: %w[project.created project.updated] } }, headers: @headers, as: :json

    assert_equal %w[project.created project.updated], endpoint.reload.events
    post rotate_organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_not_equal secret, response.parsed_body["secret"]
    delete organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :no_content
    assert_empty @organization.webhook_endpoints
    assert @organization.audit_logs.exists?(action: "integration.webhook_created", actor: @token)
  end

  test "reading needs webhooks:read and changing needs webhooks:write" do
    reader = @organization.access_tokens.create!(name: "Reader", scopes: %w[webhooks:read])
    headers = { "Authorization" => "Bearer #{reader.token}" }
    get organization_webhooks_path(@organization, format: :json), headers: headers

    assert_response :success
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Denied", url: "https://receiver.example/events", events: ["project.created"] } }, headers: headers, as: :json

    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
  end

  test "a personal token manages webhooks only while its user is an administrator" do
    membership = @organization.memberships.create!(user: users(:unassociated), role: "member")
    token = users(:unassociated).access_tokens.create!(name: "Personal", scopes: %w[webhooks:read])
    headers = { "Authorization" => "Bearer #{token.token}" }
    get organization_webhooks_path(@organization, format: :json), headers: headers

    assert_response :forbidden
    membership.update!(role: "admin")
    get organization_webhooks_path(@organization, format: :json), headers: headers

    assert_response :success
  end

  test "deliveries can be listed, tested and retried, and unknown fields are refused" do
    endpoint = @organization.webhook_endpoints.create!(name: "Slack", url: "https://receiver.example/events", events: ["project.created"])
    post test_organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :accepted
    delivery = endpoint.webhook_deliveries.sole
    post retry_organization_webhook_delivery_path(@organization, endpoint, delivery, format: :json), headers: @headers

    assert_equal "not_retryable", response.parsed_body.dig("error", "code")
    delivery.update!(status: "failed")
    post retry_organization_webhook_delivery_path(@organization, endpoint, delivery, format: :json), headers: @headers

    assert_response :accepted
    assert_predicate delivery.reload, :pending?
    get organization_webhook_deliveries_path(@organization, endpoint, format: :json), headers: @headers

    assert_equal [delivery.to_param], response.parsed_body["data"].pluck("id")
    patch organization_webhook_path(@organization, endpoint, format: :json), params: { webhook: { secret: "chosen" } }, headers: @headers, as: :json

    assert_response :bad_request
    patch organization_webhook_path(@organization, endpoint, format: :json), params: { webhook: { events: [{ "nested" => true }] } }, headers: @headers, as: :json

    assert_response :bad_request
  end

  test "another organization's webhook is not found" do
    other = organizations(:two).webhook_endpoints.create!(name: "Other", url: "https://receiver.example/events", events: ["project.created"])
    get organization_webhook_path(@organization, other, format: :json), headers: @headers

    assert_response :not_found
  end

  test "an organization token, which has no membership, can use every webhook action" do
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Bot", url: "https://receiver.example/events", events: %w[project.created] } }, headers: @headers, as: :json

    assert_response :created
    endpoint = @organization.webhook_endpoints.sole
    get organization_webhooks_path(@organization, format: :json), headers: @headers

    assert_equal [endpoint.to_param], response.parsed_body["data"].pluck("id")
    get organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :success
    patch organization_webhook_path(@organization, endpoint, format: :json), params: { webhook: { enabled: false } }, headers: @headers, as: :json

    assert_response :success
    assert_not endpoint.reload.enabled
    post rotate_organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :success
    post test_organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :accepted
    get organization_webhook_deliveries_path(@organization, endpoint, format: :json), headers: @headers

    assert_equal 1, response.parsed_body["data"].size
    endpoint.webhook_deliveries.sole.update!(status: "cancelled")
    post retry_organization_webhook_delivery_path(@organization, endpoint, endpoint.webhook_deliveries.sole, format: :json), headers: @headers

    assert_response :accepted
    delete organization_webhook_path(@organization, endpoint, format: :json), headers: @headers

    assert_response :no_content
    actions = @organization.audit_logs.where(action: %w[integration.webhook_created integration.webhook_updated integration.webhook_removed])

    assert_equal ["api"], actions.pluck(:actor_kind).uniq
    assert_equal [@token.id], actions.map { it.actor.id }.uniq
  end

  test "a personal administrator's token can use every webhook action" do
    token = users(:one).access_tokens.create!(name: "Admin", scopes: %w[webhooks:read webhooks:write])
    headers = { "Authorization" => "Bearer #{token.token}" }
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Mine", url: "https://receiver.example/events", events: %w[project.deleted] } }, headers:, as: :json

    assert_response :created
    endpoint = @organization.webhook_endpoints.sole
    post test_organization_webhook_path(@organization, endpoint, format: :json), headers: headers

    assert_response :accepted
    delete organization_webhook_path(@organization, endpoint, format: :json), headers: headers

    assert_response :no_content
    assert_equal "api", @organization.audit_logs.where(action: "integration.webhook_removed").sole.actor_kind
  end

  test "repeating a create with the same idempotency key returns the first secret and creates nothing more" do
    headers = @headers.merge("Idempotency-Key" => "create-webhook-1")
    body = { webhook: { name: "Once", url: "https://receiver.example/events", events: %w[project.created] } }
    post organization_webhooks_path(@organization, format: :json), params: body, headers:, as: :json
    first = response.parsed_body
    post organization_webhooks_path(@organization, format: :json), params: body, headers:, as: :json

    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first["secret"], response.parsed_body["secret"]
    assert_equal 1, @organization.webhook_endpoints.count
  end

  test "bad input is refused with codes, never echoed" do
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Loopback", url: "https://127.0.0.1/events", events: %w[project.created] } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal({ "error" => { "code" => "validation_failed", "fields" => ["url"] } }, response.parsed_body)
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Unknown event", url: "https://receiver.example/events", events: %w[report.created] } }, headers: @headers, as: :json

    assert_equal ["events"], response.parsed_body.dig("error", "fields")
    post organization_webhooks_path(@organization, format: :json), params: { webhook: { name: "Extra", url: "https://receiver.example/events", events: %w[project.created], generation: 9 } }, headers: @headers, as: :json

    assert_response :bad_request
  end

  test "webhooks are refused while the organization is blocked, and the identity links to them" do
    get identity_path(format: :json), headers: @headers

    assert_equal organization_webhooks_url(@organization, format: :json), response.parsed_body["organizations"].sole["webhooks_url"]
    Flipper.enable(:integrations_blocked, @organization)
    get organization_webhooks_path(@organization, format: :json), headers: @headers

    assert_response :not_found
  ensure
    Flipper.disable(:integrations_blocked)
  end

  test "a project written through the API reaches a webhook as an event" do
    token = users(:one).access_tokens.create!(name: "Writer", scopes: %w[projects:write])
    @organization.webhook_endpoints.create!(name: "Receiver", url: "https://receiver.example/events", events: WebhookEndpoint::EVENTS)
    post organization_project_management_projects_path(@organization, format: :json), params: { project: { name: "Via API" } }, headers: { "Authorization" => "Bearer #{token.token}" }, as: :json
    event = @organization.integration_events.sole

    assert_equal "project.created", event.event_type
    assert_equal response.parsed_body["id"], event.data["id"]
  end
end
