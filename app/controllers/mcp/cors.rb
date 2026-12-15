# frozen_string_literal: true

# Lets a page on any site call the MCP endpoint and read its metadata. The
# endpoint takes a bearer token and nothing a browser attaches by itself, so
# another origin can do no more from a page than it could from its own server.
module Mcp::Cors
  extend ActiveSupport::Concern

  REQUEST_HEADERS = %w[Authorization Content-Type Accept MCP-Protocol-Version Mcp-Method Mcp-Name].freeze
  # A page must read the challenge to learn where to get a token or which scope to ask for.
  RESPONSE_HEADERS = %w[WWW-Authenticate Retry-After].freeze

  included do
    # The CSP nonce would otherwise start a session and set its cookie.
    prepend_before_action { request.session_options[:skip] = true }
    before_action :allow_any_origin
  end

  private

  def allow_any_origin
    response.set_header("Access-Control-Allow-Origin", "*")
    response.set_header("Access-Control-Expose-Headers", RESPONSE_HEADERS.join(", "))
    return unless request.options?

    response.set_header("Access-Control-Allow-Methods", "GET, POST")
    response.set_header("Access-Control-Allow-Headers", REQUEST_HEADERS.join(", "))
    response.set_header("Access-Control-Max-Age", 2.hours.to_i.to_s)
    head :no_content
  end
end
