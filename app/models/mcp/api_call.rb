# frozen_string_literal: true

# Runs a tool as one in-process request to the JSON endpoint behind it, so the
# API's policies, parameter checks, representations and audit rows all apply
# and nothing is implemented twice.
class Mcp::ApiCall
  # Where the request carries its credential for ApiAccess. A Rack server files
  # client headers under HTTP_*, so no client can set this key.
  CONNECTION = "moneygun.mcp_connection"
  SETUP_CREATIONS = %w[createOrganization createInvitation createCheckoutLink].freeze

  class UnexpectedResponse < StandardError; end

  def initialize(tool, arguments, connection:, origin:)
    @tool = tool
    @arguments = canonicalize(arguments)
    @connection = connection
    @origin = origin
  end

  def result
    status, body = dispatch
    count(status)
    return MCP::Tool::Response.new([{ type: "text", text: "Done." }]) if status == 204

    data = JSON.parse(body)
    step = next_step(status, data)
    MCP::Tool::Response.new([{ type: "text", text: body }, ({ type: "text", text: step } if step)].compact,
                            structured_content: step ? data.merge("next_step" => step) : data, error: !status.between?(200, 299))
  rescue JSON::ParserError
    raise UnexpectedResponse, "#{@tool.name} answered #{status} without JSON"
  end

  private

  def canonicalize(value)
    case value
    when Hash then value.sort_by { |key, _| key.to_s }.to_h.transform_values { canonicalize(it) }
    when Array then value.map { canonicalize(it) }
    else value
    end
  end

  def request_headers
    @tool.request_headers(@arguments).tap do |headers|
      if SETUP_CREATIONS.include?(@tool.operation_id) && !headers.key?("HTTP_IDEMPOTENCY_KEY")
        # The API scopes this to the connection, which survives access-token refresh.
        headers["HTTP_IDEMPOTENCY_KEY"] = "mcp-setup-#{Digest::SHA256.hexdigest([@tool.name, @arguments].to_json)}"
      end
    end
  end

  # Which tools each assistant picks and which it gets wrong. The in-process
  # dispatch hides the tool from request instrumentation, so it is published
  # as its own event for an app's monitoring to subscribe to.
  def count(status)
    ActiveSupport::Notifications.instrument("tool_call.mcp", tool: @tool.name, status:, client: @connection.application.client_label)
  rescue StandardError
    Rails.logger.warn("MCP tool metrics could not be recorded")
  end

  # What only a person can do next, or what a newcomer's assistant should do.
  # It is in the result because every client shows the model a tool result,
  # and not every client shows it the server's instructions.
  def next_step(status, data)
    code = data.dig("error", "code")
    if code == "idempotency_key_in_progress"
      "The earlier request has not recorded an outcome. Do not retry with a new key. Read the current organization, " \
        "invitations or billing state to check whether it completed. If its outcome is still unknown, ask the person to check in the browser."
    elsif code == "agreement_required"
      "A person must accept an agreement in a browser before this works. Give them this address to open: #{agreement_url}"
    elsif code == "two_factor_required"
      "This organization requires two-factor authentication, and the connected person has not turned it on. " \
        "Give them this address to open in a browser and set it up, then try again: #{web_url(:new_user_two_factor_path)}"
    elsif @tool.operation_id == "createOrganization" && status == 201
      "The owner must accept this organization's data processing agreement in a browser before other tools work in it. " \
        "Give the person this address to open: #{web_url(:organization_path, data.fetch('id'))}"
    elsif @tool.operation_id == "getIdentity" && status == 200 && data.fetch("organizations").empty?
      "This connection reaches no organizations. Ask whether the person needs a new organization or wants to reconnect an existing one. " \
        "For a new organization, ask for its name and use create_organization."
    end
  end

  # The organization's page leads to whichever agreement is pending: the person's terms first, then its own.
  def agreement_url
    organization_id = @arguments[:organization_id]
    organization_id ? web_url(:organization_path, organization_id) : web_url(:user_terms_agreement_path)
  end

  def web_url(route, *)
    URI.join(Mcp.resource, Rails.application.routes.url_helpers.public_send(route, *)).to_s
  end

  # Straight to the router: the executor middleware would end the MCP request's
  # own execution state when the inner request completed. Current is cleared on
  # both sides, as a request of its own would find it and leave it.
  def dispatch
    Current.reset
    status, _headers, body = Rails.application.routes.call(env)
    [status, body.enum_for(:each).to_a.join]
  ensure
    body.close if body.respond_to?(:close)
    Current.reset
  end

  # Built from nothing, so the endpoint sees no header the assistant sent. The
  # audit trail needs the real caller, and links need the canonical host.
  def env
    url = URI.join(Mcp.resource, @tool.request_path(@arguments))
    url.query = @tool.request_query(@arguments).to_query.presence
    body = @tool.request_body(@arguments)
    Rails.application.env_config.merge(
      Rack::MockRequest.env_for(url.to_s, method: @tool.verb.upcase, input: body.to_s),
      request_headers,
      { CONNECTION => @connection, "CONTENT_TYPE" => ("application/json" if body), "HTTP_USER_AGENT" => @origin.user_agent,
        "action_dispatch.remote_ip" => @origin.remote_ip, "action_dispatch.request_id" => @origin.request_id }.compact
    )
  end
end
