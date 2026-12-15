# frozen_string_literal: true

# The RFC 9728 document: where an assistant gets a token for /mcp. It also
# stands in for the gem's metadata class, which the authenticator asks for the
# document's address and the scopes to name in a challenge.
module Mcp::ResourceMetadata
  def self.to_h
    { resource: Mcp.resource, authorization_servers: [Doorkeeper.config.issuer], scopes_supported:, bearer_methods_supported: %w[header],
      resource_name: Mcp.site_name, resource_documentation: docs_url }
  end

  def self.scopes_supported
    Oauth::Connection::SCOPES
  end

  def self.well_known_url
    URI.join(Mcp.resource, Rails.application.routes.url_helpers.mcp_resource_metadata_path).to_s
  end

  # The developer reference every app already serves.
  def self.docs_url
    URI.join(Mcp.resource, Rails.application.routes.url_helpers.openapi_path(format: :json)).to_s
  end
end
