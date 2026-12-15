# frozen_string_literal: true

require "test_helper"

class Avo::WebhookEndpointsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin users(:one)
    @endpoint = organizations(:one).webhook_endpoints.create!(name: "Dashboard", url: "https://receiver.example/key-in-the-path", events: %w[project.created])
  end

  test "operators see the configuration with the destination host only, never the secret or path" do
    get "/admin/avo/resources/webhook_endpoints"

    assert_response :success
    get "/admin/avo/resources/webhook_endpoints/#{@endpoint.id}"

    assert_response :success
    assert_includes response.body, "receiver.example"
    assert_no_match @endpoint.secret, response.body
    assert_no_match "key-in-the-path", response.body
  end

  test "endpoints are read-only" do
    assert_no_changes -> { @endpoint.reload.name } do
      patch "/admin/avo/resources/webhook_endpoints/#{@endpoint.id}", params: { webhook_endpoint: { name: "Changed", url: "https://elsewhere.example" } }
    end
    assert_equal "https://receiver.example/key-in-the-path", @endpoint.reload.url
  end
end
