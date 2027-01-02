# frozen_string_literal: true

# Switching organizations keeps you on the page you were already looking at, by
# rebuilding the current path for the organization you're switching into.
#
# Pages addressing a record fall back to that organization's dashboard: a
# record ID from one tenant means nothing in another. Whether the page itself is
# open to you there is the destination controller's call, same as for any other
# link in the app.
#
# Query strings are dropped: filters and pagination reference the old tenant's
# records.
class OrganizationSwitch
  delegate :url_for, :organization_dashboard_path, to: :"Rails.application.routes.url_helpers"

  # Every other route param addresses a record, and records never cross tenants.
  GENERIC_PARAMS = %i[controller action format].freeze

  def initialize(from:)
    @route = Rails.application.routes.recognize_path(from, method: :get) if from.present?
  rescue ActionController::RoutingError
    @route = nil
  end

  def current_id
    route[tenant_param] if tenant_generic?
  end

  def path_for(organization)
    return organization_dashboard_path(organization) unless tenant_generic?

    url_for(route.merge(tenant_param => organization.to_param, only_path: true))
  end

  private

  attr_reader :route

  def tenant_generic?
    route.present? && route[tenant_param].present? && (route.keys - GENERIC_PARAMS - [tenant_param]).empty?
  end

  # The organization pages address the tenant through :id, everything nested
  # under them through :organization_id.
  def tenant_param
    route[:controller] == "organizations" ? :id : :organization_id
  end
end
