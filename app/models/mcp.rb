# frozen_string_literal: true

# AI assistant connections: the OAuth server and the /mcp endpoint.
module Mcp
  # The operator's switch for assistants alone. A tool is an API call, so
  # pausing the API pauses them too.
  def self.paused?
    Flipper.enabled?(:mcp_paused) || Integrations.paused?
  end

  PATH = "/mcp"

  # The RFC 8707 resource every access token is bound to. It comes from the
  # routes' configured host (HOST in production, localhost in development), not
  # from the request at hand, so no Host header can change what a token is for.
  # Built without route helpers: Doorkeeper needs it before the routes load.
  def self.resource
    "#{origin}#{PATH}"
  end

  # The address of this application, which Doorkeeper publishes as the OAuth issuer.
  def self.origin
    options = Rails.application.routes.default_url_options
    URI::Generic.build(scheme: protocol, host: options.fetch(:host), port: options[:port]).to_s
  end

  def self.protocol
    Rails.application.config.force_ssl ? "https" : "http"
  end

  # What the server calls itself to assistants and on the consent screen.
  def self.site_name
    Rails.application.config_for(:settings).dig(:site, :name)
  end

  # Ours to switch off. The organization's own choice sits on top of it.
  def self.offered?(organization)
    !paused? && Integrations.enabled?(organization)
  end

  def self.enabled?(organization)
    offered?(organization) && organization.assistants_allowed?
  end

  # A banned or erased account gets no assistant connection.
  def self.permitted_for?(user)
    user.present? && user.can_authenticate?
  end

  def self.available_to?(user)
    permitted_for?(user) && user.memberships.active.includes(:organization).any? { enabled?(it.organization) }
  end

  # A live connection stays listed while paused, so it can still be ended.
  def self.connections_visible_to?(user)
    available_to?(user) || Oauth::Connection.active.exists?(user:)
  end
end
