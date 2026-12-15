# frozen_string_literal: true

class Organizations::SubscriptionsController < Organizations::BaseController
  before_action :require_billing_enabled
  before_action :sync_subscriptions, only: %i[checkout success]

  def index
    authorize :subscription
  end

  def checkout
    authorize :subscription
    # Past due counts as subscribed: a second checkout would create a duplicate subscription.
    return redirect_to organization_subscriptions_url(@organization) if @organization.subscribed?

    # Only configured prices: never check out an arbitrary or archived Stripe price.
    price = StripePrice.find(params.fetch(:price_id, nil))
    return redirect_to organization_subscriptions_url(@organization) if price.nil?

    is_one_time = price.one_time?

    checkout_options = {
      mode: is_one_time ? "payment" : "subscription",
      locale: I18n.locale,
      line_items: [{
        price: price.id,
        quantity: 1
      }],
      # allow_promotion_codes: true,
      # automatic_tax: { enabled: true },
      # tax_id_collection: { enabled: true },
      # consent_collection: { terms_of_service: :required },
      customer_update: { address: :auto, name: :auto },
      success_url: organization_subscriptions_success_url(@organization),
      cancel_url: organization_subscriptions_url(@organization)
    }
    checkout_options[:subscription_data] = { trial_period_days: @organization.trial_days } if !is_one_time && @organization.trial_eligible?
    @checkout_session = @organization.payment_processor.checkout(**checkout_options)

    redirect_to @checkout_session.url, allow_other_host: true, status: :see_other
  end

  def success
    authorize :subscription
    redirect_to organization_subscriptions_url(@organization)
  end

  def billing_portal
    authorize :subscription
    @portal_session = @organization.payment_processor.billing_portal(
      return_url: organization_subscriptions_url(@organization)
    )
    redirect_to @portal_session.url, allow_other_host: true, status: :see_other
  end

  private

  def sync_subscriptions
    @organization.set_payment_processor :stripe
    @organization.payment_processor.sync_subscriptions(status: "all") unless Rails.env.test?
  end

  def require_billing_enabled
    redirect_to organization_url(@organization) if Rails.application.credentials.dig(:stripe, :private_key).blank?
  end
end
