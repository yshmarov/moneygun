# frozen_string_literal: true

require "test_helper"
require "open3"

class LogStatsTest < ActiveSupport::TestCase
  test "assistant tool calls are counted per tool and client, with every non-2xx answer as failed" do
    lines = [
      "[abc] method=GET path=/p/SECRET format=html controller=UsersController action=show status=200 allocations=9 duration=12.3 request_id=abc",
      "[req] mcp_tool_call tool=get_identity status=200 client=claude.ai",
      "[req] mcp_tool_call tool=get_identity status=404 client=claude.ai",
      "[req] mcp_tool_call tool=list_projects status=200 client=a.example, b.example"
    ]
    output, status = Open3.capture2e(Rails.root.join("bin/log-stats").to_s, "--stdin", stdin_data: lines.join("\n"))

    assert_predicate status, :success?, output
    assert_match(/UsersController#show\s+1\s+0/, output)
    assert_match(/get_identity\s+2\s+1\s+claude\.ai$/, output)
    assert_match(/list_projects\s+1\s+0\s+a\.example, b\.example$/, output)
    assert_no_match(/SECRET/, output)
  end
end
