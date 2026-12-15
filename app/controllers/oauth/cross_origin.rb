# frozen_string_literal: true

# Browser-based assistants call these endpoints from their own origin. Nothing
# here reads a cookie or any other ambient credential, so every origin may
# ask. The consent screen is a navigation and never gets this.
module Oauth::CrossOrigin
  extend ActiveSupport::Concern

  included do
    class_attribute :cross_origin_method, default: "POST"
    # The CSP nonce would otherwise start a session and set its cookie.
    prepend_before_action { request.session_options[:skip] = true }
    before_action :allow_cross_origin
  end

  def preflight
    response.set_header("Access-Control-Allow-Methods", cross_origin_method)
    response.set_header("Access-Control-Allow-Headers", "Authorization, Content-Type, MCP-Protocol-Version")
    response.set_header("Access-Control-Max-Age", 1.day.to_i.to_s)
    head :no_content
  end

  private

  def allow_cross_origin
    response.set_header("Access-Control-Allow-Origin", "*")
  end
end
