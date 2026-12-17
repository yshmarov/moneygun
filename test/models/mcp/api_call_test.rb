# frozen_string_literal: true

require "test_helper"

class Mcp::ApiCallTest < ActiveSupport::TestCase
  setup do
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
    @connection = Oauth::Connection.authorize!(user: users(:one), application:, scopes: %w[members:read], organizations: [organizations(:one)])
    @origin = ActionDispatch::TestRequest.create("REMOTE_ADDR" => "203.0.113.7", "HTTP_USER_AGENT" => "Assistant/1.0", "action_dispatch.request_id" => "outer-1")
  end

  test "the request it runs starts without the caller's state and leaves none behind" do
    Current.membership = memberships(:two)
    Current.organization = organizations(:two)
    result = call("get_identity")

    assert_not result.error?
    assert_equal [organizations(:one).to_param], result.structured_content["organizations"].pluck("id")
    log = AuditLog.where(action: "integration.metadata_read").last

    assert_equal [users(:one), "mcp"], [log.actor, log.actor_kind]
    assert_nil log.organization
    assert_equal "203.0.113.7", log.metadata.dig("request", "ip_address")
    assert_empty Current.attributes.compact
  end

  test "links in the answer use the canonical host" do
    result = call("get_identity")

    assert_equal "http://example.com/organizations/#{organizations(:one).to_param}/project_management/projects.json",
                 result.structured_content.dig("organizations", 0, "projects_url")
  end

  test "each call is published as an event by tool, status and client, and a monitoring failure does not fail it" do
    events = []
    subscriber = ActiveSupport::Notifications.subscribe("tool_call.mcp") { |event| events << event.payload }
    call("get_identity")

    assert_equal [{ tool: "get_identity", status: 200, client: "assistant.example" }], events

    failing = ActiveSupport::Notifications.subscribe("tool_call.mcp") { raise StandardError }

    assert_not call("get_identity").error?
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
    ActiveSupport::Notifications.unsubscribe(failing)
  end

  test "each call is also logged by tool, status and client" do
    Rails.logger.stubs(:info)
    Rails.logger.expects(:info).with("mcp_tool_call tool=get_identity status=200 client=assistant.example")

    call("get_identity")
  end

  test "an endpoint that answers without JSON is a failure, not a result" do
    Rails.application.routes.stubs(:call).returns([200, {}, ["<html>"]])

    assert_raises(Mcp::ApiCall::UnexpectedResponse) { call("list_projects", organization_id: organizations(:one).to_param) }
    assert_empty Current.attributes.compact
  end

  private

  def call(name, **arguments)
    Mcp::ApiCall.new(Mcp::Catalog::TOOLS.find { it.name == name }, arguments, connection: @connection, origin: @origin).result
  end
end
