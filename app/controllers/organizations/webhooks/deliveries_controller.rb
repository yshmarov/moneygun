# frozen_string_literal: true

class Organizations::Webhooks::DeliveriesController < Organizations::BaseController
  allow_api_access :index, scope: "webhooks:read"
  allow_api_access :retry, scope: "webhooks:write", via: :post

  before_action :set_endpoint
  rate_limit to: 20, within: 1.minute, only: :retry, by: -> { Current.organization.id }, with: -> { rate_limited }
  before_action :require_sudo, only: :retry, unless: -> { Current.access_token }

  def index
    return head :not_acceptable unless Current.access_token

    collection = Integrations::Collection.new(@endpoint.webhook_deliveries.includes(:integration_event), params, context: "deliveries:#{Current.access_token.reference}:#{@endpoint.to_param}")
    deliveries = collection.records.map { Integrations::WebhookRepresentation.delivery(it, @endpoint) }
    next_url = organization_webhook_deliveries_url(@organization, @endpoint, cursor: collection.next_cursor, limit: params[:limit], format: :json)
    render_api_list(deliveries, collection:, next_url:)
  end

  def retry
    delivery = @endpoint.webhook_deliveries.find(params.expect(:id))
    return api_error("not_retryable", :conflict) if Current.access_token && !delivery.retryable?

    delivery.retry_delivery!
    return render json: Integrations::WebhookRepresentation.delivery(delivery.reload, @endpoint), status: :accepted if Current.access_token

    redirect_to organization_webhook_path(@organization, @endpoint), status: :see_other
  end

  private

  def set_endpoint
    return head :not_found unless Current.access_token || Integrations.enabled?(@organization)

    @endpoint = @organization.webhook_endpoints.find(params.expect(:webhook_id))
    authorize_api @endpoint, action_name == "retry" ? :retry? : :show?
  end

  def rate_limited
    return api_error("rate_limited", :too_many_requests) if Current.access_token

    redirect_to organization_webhook_path(@organization, @endpoint), alert: t("shared.errors.rate_limit")
  end
end
