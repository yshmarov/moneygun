# frozen_string_literal: true

# Webhook management for the browser (administrators) and for the API (webhooks:read
# and webhooks:write). An organization token has no membership, so nothing here may
# read Current.membership on the token path: policies run through authorize_api.
class Organizations::WebhooksController < Organizations::BaseController
  allow_api_access :index, scope: "webhooks:read"
  allow_api_access :show, scope: "webhooks:read"
  allow_api_access :create, scope: "webhooks:write", via: :post
  allow_api_access :update, scope: "webhooks:write", via: :patch
  allow_api_access :destroy, scope: "webhooks:write", via: :delete
  allow_api_access :rotate, scope: "webhooks:write", via: :post
  allow_api_access :test, scope: "webhooks:write", via: :post
  wrap_parameters false

  before_action :require_integrations
  before_action :set_endpoint, only: %i[show edit update destroy rotate test]
  rate_limit to: 20, within: 1.minute, only: %i[create update rotate test], by: -> { Current.organization.id }, with: -> { rate_limited }
  before_action :require_sudo, only: %i[new create edit update destroy rotate test], unless: -> { Current.access_token }

  def index
    authorize_api WebhookEndpoint
    endpoints = @organization.webhook_endpoints.order(created_at: :desc)
    return render_api_list(endpoints.map { api_webhook(it) }) if Current.access_token

    @endpoints = endpoints
  end

  def show
    return render json: api_webhook(@endpoint) if Current.access_token

    prepare_deliveries
  end

  def new
    @endpoint = @organization.webhook_endpoints.new(events: WebhookEndpoint::EVENTS)
    authorize @endpoint
  end

  def edit; end

  def create
    @endpoint = @organization.webhook_endpoints.new(endpoint_params)
    authorize_api @endpoint
    if @endpoint.save
      return render json: api_webhook(@endpoint, secret: @endpoint.secret), status: :created if Current.access_token

      @secret = @endpoint.secret
      prepare_deliveries
      render :show, status: :created
    else
      Current.access_token ? api_validation_failed(@endpoint) : render(:new, status: :unprocessable_content)
    end
  end

  def update
    if @endpoint.update(endpoint_params)
      return render json: api_webhook(@endpoint) if Current.access_token

      redirect_to organization_webhook_path(@organization, @endpoint)
    else
      Current.access_token ? api_validation_failed(@endpoint) : render(:edit, status: :unprocessable_content)
    end
  end

  def destroy
    @endpoint.destroy!
    return head :no_content if Current.access_token

    redirect_to organization_webhooks_path(@organization), status: :see_other
  end

  def rotate
    @endpoint.rotate_secret!
    return render json: api_webhook(@endpoint, secret: @endpoint.secret) if Current.access_token

    @secret = @endpoint.secret
    prepare_deliveries
    render :show
  end

  def test
    event = @organization.integration_events.create!(event_type: "webhook.test", data: { organization_id: @organization.to_param }, dispatched_at: Time.current)
    delivery = @endpoint.webhook_deliveries.create!(integration_event: event, generation: @endpoint.generation, next_attempt_at: Time.current)
    return render json: Integrations::WebhookRepresentation.delivery(delivery, @endpoint), status: :accepted if Current.access_token

    redirect_to organization_webhook_path(@organization, @endpoint), status: :see_other
  end

  private

  # API requests already passed the organization's activation check.
  def require_integrations
    return if Current.access_token

    visible = action_name.in?(%w[index show destroy]) ? Integrations.organization_settings_visible_to?(Current.membership) : Integrations.enabled?(@organization)
    head :not_found unless visible
  end

  def set_endpoint
    @endpoint = @organization.webhook_endpoints.find(params.expect(:id))
    authorize_api @endpoint
  end

  def endpoint_params
    return api_body("webhook", Integrations::WebhookRepresentation::WRITABLE) if Current.access_token

    params.expect(webhook_endpoint: [:name, :url, :enabled, { events: [] }]).tap { it[:events]&.reject!(&:blank?) }
  end

  # A webhook's own `url` is its destination, as in Stripe's API.
  def api_webhook(endpoint, secret: nil)
    Integrations::WebhookRepresentation.call(endpoint, secret:).merge(deliveries_url: organization_webhook_deliveries_url(@organization, endpoint, format: :json))
  end

  def prepare_deliveries
    @deliveries = @endpoint.webhook_deliveries.includes(:integration_event, :webhook_attempts).order(created_at: :desc).limit(100)
  end

  def rate_limited
    return api_error("rate_limited", :too_many_requests) if Current.access_token

    redirect_to organization_webhooks_path(@organization), alert: t("shared.errors.rate_limit")
  end
end
