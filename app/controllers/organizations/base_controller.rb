# frozen_string_literal: true

class Organizations::BaseController < ApplicationController
  include OrganizationAgreements
  include OrganizationTwoFactor

  before_action :no_store

  # the order of the before_actions is important
  before_action :set_organization
  # before_action :authorize_membership!
  before_action :set_current_membership
  before_action :require_organization_two_factor
  before_action :require_organization_agreement
  # A stored response is replayed only to a caller who still passes the checks above.
  skip_around_action :replay_idempotent_request
  around_action :replay_idempotent_request, if: :idempotent_request?
  # ensure Pundit "authorize" is called for every controller action
  after_action :verify_authorized

  # def authorize_membership!
  #   redirect_to root_path, alert: I18n.t("shared.errors.not_authorized") unless @organization.users.include?(current_user)
  #   raise Pundit::NotAuthorizedError unless @organization.users.include?(current_user)
  # end

  # def authorize_organization_admin!
  #   redirect_to organization_path(@organization), alert: I18n.t("shared.errors.not_authorized") unless Current.membership.admin?
  #   raise Pundit::NotAuthorizedError unless Current.membership.admin?
  # end

  def authorize_organization_owner!
    redirect_to organization_path(@organization), alert: I18n.t("shared.errors.not_authorized") unless @organization.owner?(current_user)
  end

  def require_subscription
    return if Current.organization.has_access?

    flash[:alert] = t("shared.errors.not_subscribed")
    redirect_to organization_subscriptions_url(Current.organization)
  end

  private

  def set_organization
    organizations = Current.organization_key? ? Organization.kept.where(id: Current.access_token.organization_id) : current_user.active_organizations
    @organization = organizations.find(params.expect(:organization_id))
  rescue ActiveRecord::RecordNotFound
    return api_error("not_found", :not_found) if Current.access_token

    redirect_to organizations_path, alert: t("shared.errors.not_authorized")
  end

  def set_current_membership
    return set_api_organization if Current.organization_key?

    Current.membership = current_user.memberships.active.find_by(organization: @organization)
    Current.organization = Current.membership&.organization
    unless Current.membership
      return api_error("not_found", :not_found) if Current.access_token

      return redirect_to(default_authenticated_path, alert: t("shared.errors.not_authorized"))
    end

    set_api_organization if Current.access_token
  end

  # Every token request rechecks that the token still reaches the organization
  # and that integrations are on for it, so a block or a removed membership
  # takes effect on the next request.
  def set_api_organization
    Current.organization = @organization
    allowed = Current.organization_key? ? Current.access_token.permits?(@organization) : Current.access_token.permits?(Current.membership)
    return api_error("not_found", :not_found) unless allowed && Integrations.enabled?(@organization)

    api_error("rate_limited", :too_many_requests) unless api_rate_limit("organization:#{@organization.id}", 300)
  end

  # An organization token has no role. Its scope was checked before the action,
  # and it covers the whole organization, as an administrator's view does.
  def authorize_api(record, query = nil)
    Current.organization_key? ? skip_authorization : authorize(record, query)
  end

  # Oldest first, so a log collector can resume from created_after. Reading the
  # log is itself audited, by count rather than IDs, so each poll adds one row.
  def render_api_audit_logs(logs)
    filters = request.query_parameters.except("cursor", "limit", "format")
    raise Integrations::InvalidRequest unless (filters.keys - %w[created_after]).empty?

    logs = logs.where("audit_logs.created_at > ?", api_time(filters["created_after"])) if filters["created_after"].present?
    # An entry is stamped before its transaction commits, so a newer one can
    # appear first. Waiting a minute lets every slow write land before a
    # collector resumes past its timestamp.
    logs = logs.where(audit_logs: { created_at: ..1.minute.ago })
    context = [Current.access_token.reference, request.path, filters.sort].to_json
    collection = Integrations::Collection.new(logs, params, context:)
    records = collection.records
    ActiveRecord::Associations::Preloader.new(records:, associations: :actor).call
    AuditLog.preload_actor_users(records)
    Integrations.audit!("integration.metadata_read", **Current.access_token.audit_reference, resource: controller_path, record_count: records.size)
    next_url = url_for(**filters.symbolize_keys, cursor: collection.next_cursor, limit: params[:limit], format: :json, only_path: false)
    render_api_list(records.map { Integrations::AuditLogRepresentation.call(it) }, collection:, next_url:)
  end

  def pundit_user
    Current.membership
  end
end
