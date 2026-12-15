# frozen_string_literal: true

require "test_helper"

class Organizations::WebhooksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    sign_in users(:one)
  end

  test "create rotate test inspect and delete a subscription" do
    authenticate_sudo users(:one)
    get new_organization_webhook_path(@organization)

    assert_response :success
    post organization_webhooks_path(@organization), params: { webhook_endpoint: { name: "Example", url: "https://receiver.example/events", events: ["project.created"], enabled: "1" } }

    assert_response :created
    endpoint = @organization.webhook_endpoints.sole
    original_secret = endpoint.secret

    assert_includes response.body, original_secret
    get organization_webhook_path(@organization, endpoint)

    assert_response :success
    assert_not_includes response.body, original_secret
    post rotate_organization_webhook_path(@organization, endpoint)

    assert_response :success
    assert_not_equal original_secret, endpoint.reload.secret
    post test_organization_webhook_path(@organization, endpoint)

    assert_response :see_other
    assert_equal "webhook.test", endpoint.webhook_deliveries.sole.integration_event.event_type
    get organization_webhook_path(@organization, endpoint)

    assert_response :success
    assert_difference -> { @organization.audit_logs.where(action: "integration.webhook_removed").count }, 1 do
      delete organization_webhook_path(@organization, endpoint)
    end

    assert_response :see_other
    assert_empty @organization.webhook_endpoints
  end

  test "delivery history shows stable event IDs health and only scheduled retry times" do
    endpoint = @organization.webhook_endpoints.create!(name: "Health", url: "https://receiver.example/events", events: ["project.created"])
    event = @organization.integration_events.create!(event_type: "webhook.test", data: { organization_id: @organization.to_param }, dispatched_at: Time.current)
    delivery = endpoint.webhook_deliveries.create!(integration_event: event, generation: endpoint.generation, attempts: 1, next_attempt_at: 5.minutes.from_now)
    delivery.webhook_attempts.create!(number: 1, response_code: 503)
    get organization_webhook_path(@organization, endpoint)

    assert_select "code", text: event.to_param
    assert_select "time[datetime=?]", delivery.next_attempt_at.iso8601
    assert_select "[role=status]", count: 0
    Flipper.enable(:integrations_paused)
    get organization_webhook_path(@organization, endpoint)

    assert_select "p", text: I18n.t("integrations.webhooks.retry_paused")
    Flipper.disable(:integrations_paused)
    delivery.update!(status: "failed")
    endpoint.record_delivery_result!(delivery)
    get organization_webhook_path(@organization, endpoint)

    assert_select "[role=status]", text: /#{Regexp.escape(I18n.t('integrations.webhooks.failure_warning'))}/
    assert_select "p", text: /#{Regexp.escape(I18n.t('integrations.webhooks.next_retry'))}/, count: 0
    get organization_webhooks_path(@organization)

    assert_select "span", text: I18n.t("integrations.webhooks.failure_subject")
    delivery.retry_delivery!
    get organization_webhook_path(@organization, endpoint)

    assert_select "time[datetime=?]", delivery.next_attempt_at.iso8601
    endpoint.rotate_secret!
    get organization_webhook_path(@organization, endpoint)

    assert_select "[role=status]", count: 0
    assert_select "p", text: /#{Regexp.escape(I18n.t('integrations.webhooks.next_retry'))}/, count: 0
  end

  test "a pause hides management from an organization with no webhooks" do
    Flipper.enable(:integrations_paused)
    get organization_webhooks_path(@organization)

    assert_response :not_found
  end

  test "members and viewers cannot see or change organization webhooks" do
    endpoint = @organization.webhook_endpoints.create!(name: "Admin endpoint", url: "https://receiver.example/events", events: ["project.created"])
    membership = @organization.memberships.create!(user: users(:unassociated), role: "member")
    sign_in users(:unassociated)
    %w[member viewer].each do |role|
      membership.update!(role:)
      get organization_webhooks_path(@organization)

      assert_response :not_found
      patch organization_webhook_path(@organization, endpoint), params: { webhook_endpoint: { url: "https://another.example/events" } }

      assert_response :redirect
      assert_equal "https://receiver.example/events", endpoint.reload.url
    end
  end

  test "a pause allows endpoint removal but prevents sending" do
    endpoint = @organization.webhook_endpoints.create!(name: "Test", url: "https://receiver.example/events", events: ["project.created"])
    authenticate_sudo users(:one)
    Flipper.enable(:integrations_paused)
    get organization_webhook_path(@organization, endpoint)

    assert_response :success
    assert_no_difference "IntegrationEvent.count" do
      post test_organization_webhook_path(@organization, endpoint)
    end

    assert_response :not_found
    delete organization_webhook_path(@organization, endpoint)

    assert_response :see_other
    assert_not WebhookEndpoint.exists?(endpoint.id)
  end

  test "outbound test requests are rate limited" do
    endpoint = @organization.webhook_endpoints.create!(name: "Test", url: "https://receiver.example/events", events: ["project.created"])
    authenticate_sudo users(:one)
    Rails.cache.stubs(:increment).returns(21)
    assert_no_difference "IntegrationEvent.count" do
      post test_organization_webhook_path(@organization, endpoint)
    end

    assert_redirected_to organization_webhooks_path(@organization)
    assert_equal I18n.t("shared.errors.rate_limit"), flash[:alert]
  end

  test "invalid destinations do not create endpoints" do
    authenticate_sudo users(:one)
    assert_no_difference "WebhookEndpoint.count" do
      post organization_webhooks_path(@organization), params: { webhook_endpoint: { name: "Example", url: "https://127.0.0.1/events", events: ["project.created"] } }
    end
    assert_response :unprocessable_content
  end

  test "the creation form explains the organization webhook limit" do
    authenticate_sudo users(:one)
    WebhookEndpoint::MAX_PER_ORGANIZATION.times do
      @organization.webhook_endpoints.create!(name: "Existing", url: "https://receiver.example", events: ["project.created"])
    end
    assert_no_difference "WebhookEndpoint.count" do
      post organization_webhooks_path(@organization), params: { webhook_endpoint: { name: "Overflow", url: "https://receiver.example", events: ["project.created"] } }
    end

    assert_response :unprocessable_content
    assert_includes response.body, I18n.t("integrations.webhooks.limit", limit: WebhookEndpoint::MAX_PER_ORGANIZATION)
  end
end
