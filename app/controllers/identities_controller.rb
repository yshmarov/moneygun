# frozen_string_literal: true

# Where an API client starts: who the token is, what it may do, and which
# organizations it reaches, each with links to its resources.
class IdentitiesController < ApplicationController
  allow_api_access :show, scope: nil

  def show
    return head :not_acceptable unless Current.access_token

    raise Integrations::InvalidRequest unless request.query_parameters.except("cursor", "limit", "format").empty?

    organizations = reachable_organizations
    return api_error("not_found", :not_found) if organizations.empty?

    collection = Integrations::Collection.new(Organization.where(id: organizations.map(&:id)), params, context: "identity:#{Current.access_token.reference}")
    organizations = collection.records
    response.set_header("Link", %(<#{identity_url(cursor: collection.next_cursor, limit: params[:limit], format: :json)}>; rel="next")) if collection.next_cursor
    audit_metadata_read(organizations)
    token = Current.access_token
    # record_activity writes last_used_at with update_all, so the loaded value is still the previous use.
    render json: { type: token.credential_type, name: token.name, last_four: token.token_last_four, scopes: token.scopes,
                   expires_at: token.expires_at.utc.iso8601, last_used_at: token.last_used_at&.utc&.iso8601,
                   organizations: organizations.map { { id: it.to_param, name: it.name, **api_organization_links(it) } }, next_cursor: collection.next_cursor }
  end

  private

  def reachable_organizations
    if Current.organization_key?
      Current.organization = Current.access_token.organization
      return Organization.where(id: Current.organization.id).select { Integrations.enabled?(it) }
    end

    current_user.active_organizations.select { Integrations.enabled?(it) }
  end
end
