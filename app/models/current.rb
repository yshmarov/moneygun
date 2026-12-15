# frozen_string_literal: true

class Current < ActiveSupport::CurrentAttributes
  attribute :session, :user, :membership, :organizations, :organization, :request_context, :actor_kind,
            :scim_connection, :sso_connection, :access_token

  def session=(value)
    super
    self.user = value&.user
  end

  def audit_actor_kind
    actor_kind.presence || (membership ? "member" : "system")
  end

  def organization_key?
    access_token.is_a?(Organization::AccessToken)
  end

  # An AI assistant acting for a person through /mcp.
  def assistant_connection?
    access_token.is_a?(Oauth::Connection)
  end

  # An organization token has no member behind it, so the token itself is the actor.
  def audit_actor
    membership || (access_token if organization_key?)
  end
end
