# frozen_string_literal: true

# Makes a Stripe account match config/settings.yml: the product and its prices,
# the plan choices in the customer portal, and the webhook endpoint. Safe to run
# again: what already matches is left alone. See docs/stripe-integration.md.
class StripeSetup
  class Conflict < StandardError; end

  # Every event Pay handles. payment_method.card_automatically_updated is left
  # out: it is the old name of automatically_updated and Stripe rejects it.
  WEBHOOK_EVENTS = %w[
    account.updated
    charge.captured
    charge.refunded
    charge.succeeded
    charge.updated
    checkout.session.async_payment_succeeded
    checkout.session.completed
    customer.deleted
    customer.subscription.created
    customer.subscription.deleted
    customer.subscription.trial_will_end
    customer.subscription.updated
    customer.updated
    invoice.payment_action_required
    invoice.payment_failed
    invoice.upcoming
    invoice.updated
    payment_intent.succeeded
    payment_method.attached
    payment_method.automatically_updated
    payment_method.detached
    payment_method.updated
  ].freeze

  # webhook_host is blank on a development machine, where `stripe listen`
  # forwards the events instead.
  def initialize(webhook_host:, client: Pay::Stripe.client, output: $stdout)
    @webhook_host = webhook_host
    @stripe = client.v1
    @output = output
    @plans = StripePrice.plans
  end

  def call
    existing = current_prices
    product = find_or_create_product(existing.values)
    @plans.each { |lookup_key, plan| sync_price(lookup_key, plan, existing[lookup_key], product) }
    sync_portal
    sync_webhook_endpoint
    report_tax if StripePrice.collect_tax?
    StripePrice.clear_cache
  end

  private

  def current_prices
    @stripe.prices.list({ lookup_keys: @plans.keys, active: true, limit: 100 }).data.index_by(&:lookup_key)
  end

  # The product of a price we already have comes first, so prices that were made
  # by hand and given a lookup key keep their product.
  def find_or_create_product(prices)
    adopted = prices.map(&:product).uniq.map { adopt_product(it) }
    return adopted.first if adopted.any?

    product = @stripe.products.list({ active: true, limit: 100 }).auto_paging_each.find { it.metadata["app"] == app_key }
    return product.tap { say "Product #{it.id} found" } if product

    @stripe.products.create({ name: site_name, metadata: { app: app_key } }).tap { say "Product #{it.id} created" }
  end

  # Two applications on one Stripe account with the same lookup keys would
  # archive each other's prices.
  def adopt_product(id)
    product = @stripe.products.retrieve(id)
    owner = product.metadata["app"]
    return product if owner.blank? || owner == app_key

    raise Conflict, "The lookup keys in config/settings.yml already belong to \"#{owner}\" (product #{id}). " \
                    "Choose other keys, or set the product's \"app\" metadata to \"#{app_key}\" if it is this application."
  end

  def sync_price(lookup_key, plan, current, product)
    return say("#{lookup_key}: #{current.id} is up to date") if current && matches?(current, plan) && tax_settled?(current)

    # Stripe lets an unspecified tax behavior be set once, without a new price.
    if current && matches?(current, plan) && current.tax_behavior == "unspecified"
      @stripe.prices.update(current.id, { tax_behavior: "exclusive" })
      return say("#{lookup_key}: #{current.id} now excludes tax")
    end

    price = create_price(lookup_key, plan, current&.product || product.id)
    say "#{lookup_key}: #{price.id} created"
    archive(current, replacement: price) if current
  end

  def matches?(price, plan)
    price.unit_amount == plan[:unit_amount] && price.currency == plan[:currency] &&
      price.recurring&.interval == plan[:interval] && (price.recurring&.interval_count || 1) == 1
  end

  # A price that someone made by hand keeps its tax behavior until tax is collected.
  def tax_settled?(price)
    !StripePrice.collect_tax? || price.tax_behavior == "exclusive"
  end

  def create_price(lookup_key, plan, product_id)
    @stripe.prices.create({
      product: product_id,
      lookup_key:,
      transfer_lookup_key: true,
      unit_amount: plan[:unit_amount],
      currency: plan[:currency],
      tax_behavior: "exclusive",
      recurring: plan[:interval] && { interval: plan[:interval] }
    }.compact)
  end

  # Archiving stops new checkouts only: existing subscriptions keep their price.
  # Stripe refuses to archive a product's default price, so that moves first.
  def archive(price, replacement:)
    product = @stripe.products.retrieve(price.product)
    @stripe.products.update(product.id, { default_price: replacement.id }) if product.default_price == price.id
    @stripe.prices.update(price.id, { active: false })
    say "#{price.lookup_key}: #{price.id} archived"
  end

  # Sessions use the default configuration, and only the Dashboard can create
  # that one: a configuration created through the API would never be used.
  def sync_portal
    configuration = @stripe.billing_portal.configurations.list({ is_default: true, limit: 1 }).data.first
    unless configuration
      return warn_about("The customer portal has no settings yet. Save them once at " \
                        "https://dashboard.stripe.com/settings/billing/portal and run this again.")
    end

    features = { subscription_update: { products: portal_products } }
    if StripePrice.collect_tax?
      allowed = configuration.features.customer_update&.allowed_updates.to_a | %w[address tax_id]
      features[:customer_update] = { enabled: true, allowed_updates: allowed }
    end
    @stripe.billing_portal.configurations.update(configuration.id, { features: })
    return say("Customer portal offers the current prices") if configuration.features.subscription_update&.enabled

    warn_about("Customers cannot switch plans: that is turned off in the customer portal settings. " \
               "Turn it on at https://dashboard.stripe.com/settings/billing/portal if you want it.")
  end

  def portal_products
    current_prices.values.select(&:recurring).group_by(&:product).map { |product, prices| { product:, prices: prices.map(&:id) } }
  end

  def sync_webhook_endpoint
    return say("No HOST set, webhook endpoint skipped") if @webhook_host.blank?

    url = "https://#{@webhook_host}/pay/webhooks/stripe"
    endpoint = @stripe.webhook_endpoints.list({ limit: 100 }).auto_paging_each.find { it.url == url }
    return create_webhook_endpoint(url) unless endpoint

    missing = endpoint.enabled_events.include?("*") ? [] : WEBHOOK_EVENTS - endpoint.enabled_events
    @stripe.webhook_endpoints.update(endpoint.id, { enabled_events: endpoint.enabled_events | missing }) if missing.any?
    say "Webhook endpoint #{url} is up to date"
  end

  def create_webhook_endpoint(url)
    endpoint = @stripe.webhook_endpoints.create({ url:, enabled_events: WEBHOOK_EVENTS, api_version: Stripe.api_version })
    say "Webhook endpoint #{url} created"
    warn_about "Add this signing secret to the credentials (stripe.signing_secret). Stripe shows it once: #{endpoint.secret}"
  end

  def report_tax
    if @stripe.tax.settings.retrieve.status != "active"
      warn_about "Stripe Tax is not set up, so checkout will fail. Finish https://dashboard.stripe.com/settings/tax or set collect_tax to false."
    elsif @stripe.tax.registrations.list({ status: "active", limit: 1 }).data.empty?
      warn_about "Stripe Tax has no registration, so no tax is collected anywhere. Add yours at https://dashboard.stripe.com/tax/registrations."
    else
      say "Stripe Tax is active"
    end
  end

  def site_name
    Rails.application.config_for(:settings).dig(:site, :name)
  end

  def app_key
    site_name.parameterize
  end

  def say(message)
    @output.puts "  #{message}"
  end

  def warn_about(message)
    @output.puts "  ! #{message}"
  end
end
