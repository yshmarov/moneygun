# frozen_string_literal: true

class Organizations::SubscriptionsController < Organizations::BaseController
  allow_api_access :index, scope: "billing:read"
  allow_api_access :checkout, scope: "billing:write", via: :post
  allow_api_access :billing_portal, scope: "billing:write", via: :post
  wrap_parameters false

  before_action :require_billing_enabled, unless: -> { Current.access_token }
  before_action -> { api_error("not_found", :not_found) unless StripePrice.configured? }, only: %i[checkout billing_portal], if: -> { Current.access_token }
  before_action :sync_subscriptions, only: %i[checkout success], unless: -> { Current.access_token }

  def index
    authorize_api :subscription
    render json: Integrations::BillingRepresentation.call(@organization) if Current.access_token
  end

  # The browser follows a GET redirect to Stripe. The API takes a POST and hands back
  # the Checkout URL instead: a person completes payment on Stripe's page.
  def checkout
    return head :not_found if request.post? && !Current.access_token

    authorize_api :subscription
    # Past due counts as subscribed: a second checkout would create a duplicate subscription.
    if @organization.subscribed?
      return api_error("already_subscribed", :conflict) if Current.access_token

      return redirect_to organization_subscriptions_url(@organization)
    end

    # Only configured prices: never check out an arbitrary or archived Stripe price.
    price = StripePrice.find(Current.access_token ? api_body("subscription", { "price_id" => [String] })["price_id"] : params.fetch(:price_id, nil))
    if price.nil?
      return api_invalid_fields("price_id") if Current.access_token

      return redirect_to organization_subscriptions_url(@organization)
    end

    if Current.access_token
      @organization.set_payment_processor :stripe
      existing = Integrations::CheckoutLink.find(@organization, price:)
      return render_billing_link("integration.billing_checkout_retrieved", existing) if existing
    end

    is_one_time = price.one_time?

    checkout_options = {
      mode: is_one_time ? "payment" : "subscription",
      locale: I18n.locale,
      line_items: [{
        price: price.id,
        quantity: 1
      }],
      # allow_promotion_codes: true,
      # consent_collection: { terms_of_service: :required },
      customer_update: { address: :auto, name: :auto },
      success_url: organization_subscriptions_success_url(@organization),
      cancel_url: organization_subscriptions_url(@organization)
    }
    checkout_options[:subscription_data] = { trial_period_days: @organization.trial_days } if !is_one_time && @organization.trial_eligible?
    checkout_options.merge!(tax_options) if StripePrice.collect_tax?
    @checkout_session = @organization.payment_processor.checkout(**checkout_options)
    return render_billing_link("integration.billing_checkout_created", @checkout_session) if Current.access_token

    redirect_to @checkout_session.url, allow_other_host: true, status: :see_other
  end

  def success
    authorize :subscription
    redirect_to organization_subscriptions_url(@organization)
  end

  def billing_portal
    authorize_api :subscription
    return api_error("no_subscription", :conflict) if Current.access_token && @organization.payment_processor&.processor_id.blank?

    @portal_session = @organization.payment_processor.billing_portal(
      return_url: organization_subscriptions_url(@organization)
    )
    return render_billing_link("integration.billing_portal_created", @portal_session) if Current.access_token

    redirect_to @portal_session.url, allow_other_host: true, status: :see_other
  end

  private

  # Stripe works out the tax from the billing address. A business that enters a
  # valid tax ID is charged none where the reverse charge applies.
  def tax_options
    { automatic_tax: { enabled: true }, tax_id_collection: { enabled: true }, billing_address_collection: "required" }
  end

  # A billing portal link lets whoever holds it manage the subscription until it
  # expires, so creating one is audited like any other access.
  def render_billing_link(action, session)
    Integrations.audit!(action, **Current.access_token.audit_reference)
    expires_at = session.try(:expires_at)
    render json: { url: session.url, expires_at: expires_at && Time.zone.at(expires_at).utc.iso8601 }, status: :created
  end

  def sync_subscriptions
    @organization.set_payment_processor :stripe
    @organization.payment_processor.sync_subscriptions(status: "all") unless Rails.env.test?
  end

  def require_billing_enabled
    redirect_to organization_url(@organization) if Rails.application.credentials.dig(:stripe, :private_key).blank?
  end
end
