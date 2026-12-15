# frozen_string_literal: true

# The MCP endpoint (Streamable HTTP with JSON responses). An assistant holding
# an OAuth access token calls the API's operations here as tools.
class Mcp::ServerController < ActionController::API
  # The header is for the client. A person, or an assistant that tests the address with curl, reads this.
  UNAUTHORIZED = "This is the #{Mcp.site_name} MCP server for AI assistants. Add this address to your assistant " \
                 "as a remote MCP server or custom connector, and the assistant opens a page to sign in.\n".freeze

  wrap_parameters false
  before_action -> { head :service_unavailable, retry_after: Integrations::RETRY_AFTER }, if: -> { Mcp.paused? }
  before_action :no_store
  include Mcp::Cors

  # An assistant tells the person to add this address, and some open it in a browser instead.
  # The connected apps page says what to do with it, after sign-in.
  before_action -> { redirect_to user_connected_apps_url }, if: -> { request.get? && request.headers["Accept"].to_s.include?("text/html") }
  before_action -> { head :method_not_allowed, allow: "POST" }, unless: -> { request.post? }
  before_action :authenticate
  # Hosted assistants send every customer's requests from a few addresses, so
  # only requests without a usable token count against the address.
  rate_limit to: 120, within: 1.minute, name: "address", by: -> { anonymous_ip }, unless: -> { @connection }, with: :rate_limited
  before_action :refuse, unless: -> { @connection }
  rate_limit to: 120, within: 1.minute, name: "connection", by: -> { @connection.id }, with: :rate_limited

  def handle
    @connection.record_activity(:used)
    answer Mcp::Server.new(@connection, request).response
  end

  private

  def authenticate
    authenticator = Mcp::Server.authenticator
    @connection = authenticator.authenticate(request.env)
  rescue MCP::Server::OAuth::Error => e
    @challenge = authenticator.challenge_response(e)
  end

  def refuse
    status, headers = @challenge
    response.headers.merge!(headers.except("content-type"))
    render plain: UNAUTHORIZED, status:
  end

  # Rate-limit keys sit in the cache, which holds no raw addresses.
  def anonymous_ip
    Digest::SHA256.hexdigest("#{request.remote_ip}-#{Rails.application.secret_key_base.first(16)}")[..15]
  end

  def rate_limited
    head :too_many_requests, retry_after: "60"
  end

  def answer((status, headers, body))
    response.headers.merge!(headers)
    body.empty? ? head(status) : render(body: body.join, status:, content_type: headers["content-type"])
  end
end
