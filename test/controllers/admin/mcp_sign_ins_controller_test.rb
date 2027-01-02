# frozen_string_literal: true

require "test_helper"

class Admin::McpSignInsControllerTest < ActionDispatch::IntegrationTest
  AUTHORIZE_PATH = "/admin/avo/mcp_server/authorize?client_id=c&state=s"

  test "a signed-out visitor signs in and comes back to the consent page" do
    get AUTHORIZE_PATH

    assert_redirected_to new_session_path
    assert_equal "http://www.example.com#{AUTHORIZE_PATH}", session[:return_to_after_authenticating]
  end

  test "a signed-in user without admin access still gets not found" do
    sign_in users(:two)

    get AUTHORIZE_PATH

    assert_response :not_found
  end
end
