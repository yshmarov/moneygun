# frozen_string_literal: true

# Mcp::ApiCall publishes every tool call as "tool_call.mcp"; this is where the
# application chooses to measure it: one line in the application log, to see
# which tools each assistant picks and which it gets wrong. Tool, status and
# client only, no arguments.
ActiveSupport::Notifications.subscribe("tool_call.mcp") do |event|
  payload = event.payload
  Rails.logger.info("mcp_tool_call tool=#{payload[:tool]} status=#{payload[:status]} client=#{payload[:client]}")
end
