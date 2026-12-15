# frozen_string_literal: true

# Answers one request to the MCP endpoint through the official gem. Nothing is
# kept between requests: no session and no stream, so any process can answer.
class Mcp::Server
  # %<name>s is the site name from config/settings.yml, so an app built from
  # Moneygun speaks in its own name.
  INSTRUCTIONS = <<~TEXT.squish.freeze
    %<name>s is a multi-tenant application. These tools read and manage the projects, members, invitations,
    webhooks, audit trail and billing of the organizations the person connected. Start with get_identity. It lists the
    organizations you can reach, and organization-scoped tools need an organization_id from that list. If the
    list is empty, ask whether the person needs a new organization or wants to reconnect an existing one.
    Create a new organization with create_organization only when requested. The owner of a new organization
    must accept its data processing agreement in a browser. Until then its tools answer agreement_required:
    give the person the address %<organization_url>s to open, with the organization's id in place of
    organization_id, and continue when they have accepted. You act as the connected person with their current
    role; tool descriptions call this a personal token. Permissions belong to the whole connection, not to one
    organization. The person cannot add a permission or an existing organization on their own: the consent
    screen only lists what the assistant asks for, and the person ticks the organizations there. If a tool
    answers 403 for a missing scope, or the person wants another existing organization, tell them to reconnect
    %<name>s in this assistant and approve the new consent screen. Do not save a detail or a setting the
    person did not give you until they confirm it. A list returns next_cursor; pass it as cursor to read the
    next page. An organization absent from get_identity may be outside the consent, not nonexistent. Ask before
    creating another. Reuse the same idempotency_key and arguments on retries. For create_organization,
    create_invitation and create_checkout_link, an omitted key defaults to the same request's key within this
    connection for 24 hours. An intentional new creation needs a distinct explicit key. After renewed consent
    or 24 hours, inspect saved state before creating anything. Billing tools return a link for a person to
    open and never pay.
  TEXT
  MAX_REQUEST_BYTES = 1.megabyte
  # The gem also reports a client's own mistakes, such as an unknown tool. Only our failures are errors.
  CONFIGURATION = MCP::Configuration.new(
    exception_reporter: ->(error, _context) { Rails.error.report(error, handled: true, source: "mcp") unless error.is_a?(MCP::Server::RequestHandlerError) }
  )

  def self.instructions
    format(INSTRUCTIONS, name: Mcp.site_name,
                         organization_url: Rails.application.routes.url_helpers.organization_url("organization_id", protocol: Mcp.protocol))
  end

  def self.authenticator
    MCP::Server::OAuth::Authenticator.new(token_verifier: self, resource_metadata: Mcp::ResourceMetadata)
  end

  # The authenticator's verifier: the usable connection behind a bearer token, or nil.
  def self.verify(token)
    connection = Oauth::Connection.authenticate(token)
    code = connection&.refusal_code
    connection.record_activity(:refused, code:) if code
    connection unless code
  end

  def initialize(connection, request)
    @connection = connection
    @request = request
  end

  # A Rack response. A tool the connection has no scope for turns the whole
  # answer into the 403 that tells the assistant which scope to ask for.
  def response
    answer = transport.handle_request(@request)
    @missing_scope ? scope_challenge : answer
  end

  def run(tool, arguments)
    return refuse_scope(tool.scope) if tool.scope && @connection.scopes.exclude?(tool.scope)

    Mcp::ApiCall.new(tool, arguments, connection: @connection, origin: @request).result
  rescue Mcp::Tool::InvalidArguments
    failure("A path argument is not a record ID.")
  end

  private

  # The gem refuses a Host other than ours, which stops DNS rebinding, and an
  # Origin it was not told about. Mcp::Cors lets any origin call, so the
  # caller's own origin is the one it is told about.
  def transport
    server = MCP::Server.new(name: Mcp.site_name.parameterize, title: Mcp.site_name, version: Mcp::Catalog::VERSION, instructions: self.class.instructions,
                             tools: Mcp::Catalog::TOOLS.map(&:definition), capabilities: { tools: {} },
                             server_context: { server: self }, configuration: CONFIGURATION)
    MCP::Server::Transports::StreamableHTTPTransport.new(server, stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
                                                                 allowed_hosts: [URI(Mcp.resource).host], max_request_bytes: MAX_REQUEST_BYTES,
                                                                 allowed_origins: [@request.get_header("HTTP_ORIGIN")&.b].compact)
                                                    .tap { server.transport = it }
  end

  def refuse_scope(scope)
    @connection.record_activity(:refused, code: "insufficient_scope")
    @missing_scope = scope
    failure("This tool needs the #{scope} scope.")
  end

  # A client asks for exactly the scopes a challenge names, so it names the
  # ones the connection has too, or the next consent would lose them.
  def scope_challenge
    MCP::Server::OAuth::Challenge.insufficient_scope_response(error_description: "This tool needs the #{@missing_scope} scope.",
                                                              scope: (@connection.scopes | [@missing_scope]).join(" "),
                                                              resource_metadata: Mcp::ResourceMetadata.well_known_url)
  end

  def failure(text)
    MCP::Tool::Response.new([{ type: "text", text: }], error: true)
  end
end
