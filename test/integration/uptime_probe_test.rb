# frozen_string_literal: true

require "test_helper"

# The pages scripts/uptime watches by default (see its wrangler.jsonc): signed
# out, as the monitor asks for them. If one of these changes, change the probes
# with it, or a fresh install reports itself down.
class UptimeProbeTest < ActionDispatch::IntegrationTest
  HEADERS = { "User-Agent" => "Moneygun-Uptime/1.0" }.freeze

  test "the home page answers a signed-out visitor with a redirect" do
    get root_path, headers: HEADERS

    assert_response :redirect
  end

  test "the sign-in page answers with the form the default probe looks for" do
    get new_session_path, headers: HEADERS

    assert_response :success
    assert_includes response.body, %(action="/session")
    assert_includes Rails.root.join("scripts/uptime/src/config.ts").read, %('action="/session"')
  end
end
