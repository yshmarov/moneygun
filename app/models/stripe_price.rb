# frozen_string_literal: true

# Plain Ruby object representing a Stripe price.
# Not backed by a database - fetches from Stripe API with caching.
class StripePrice
  CACHE_KEY = "stripe_prices"
  CACHE_EXPIRY = 10.minutes

  attr_reader :id, :unit_amount, :currency, :interval, :product_id, :active, :nickname

  def initialize(id:, unit_amount:, currency:, interval:, product_id:, active:, nickname:)
    @id = id
    @unit_amount = unit_amount
    @currency = currency
    @interval = interval
    @product_id = product_id
    @active = active
    @nickname = nickname
  end

  def one_time?
    interval == "one_time"
  end

  def recurring?
    !one_time?
  end

  def [](key)
    public_send(key)
  end

  class << self
    # The plans on offer, keyed by Stripe lookup key. Amounts in Stripe follow
    # these settings through `bin/rails stripe:setup`.
    def plans
      Rails.application.config_for(:settings).fetch(:plans, {}).transform_keys(&:to_s)
    end

    def collect_tax?
      Rails.application.config_for(:settings)[:collect_tax] == true
    end

    # Ask Pay, not the credentials: Pay charges with its own lookup (an
    # environment override, then the environment's block, then the top level),
    # so a separate read can report a key that Pay will not use.
    def configured?
      Pay::Stripe.private_key.present?
    end

    # An outage is not cached, so plans return as soon as Stripe does.
    def all
      Rails.cache.fetch(CACHE_KEY, expires_in: CACHE_EXPIRY) { fetch_all }
    rescue Stripe::StripeError => e
      Rails.logger.error("Failed to fetch Stripe prices: #{e.message}")
      []
    end

    # Returns a price only if it is one of the offered, active plans. Use this
    # for any flow where the caller can influence the price ID (checkout):
    # never return an arbitrary or archived Stripe price.
    def find(price_id)
      return nil if price_id.blank?

      all.find { |price| price.id == price_id }
    end

    # Returns a price by ID, falling back to a direct Stripe fetch for prices no
    # longer offered (e.g. a replaced price an existing subscription is still on).
    # Never use this with caller-supplied input.
    def lookup(price_id)
      return nil if price_id.blank?

      all.find { |price| price.id == price_id } || fetch_one(price_id)
    end

    def clear_cache
      Rails.cache.delete(CACHE_KEY)
    end

    private

    def fetch_all
      return [] unless configured?

      keys = plans.keys
      return [] if keys.empty?

      # Archived prices must not be offered for new checkouts.
      found = Stripe::Price.list(lookup_keys: keys, active: true, limit: 100).data
      missing = keys - found.map(&:lookup_key)
      Rails.logger.warn("No active Stripe price for #{missing.to_sentence}. Run bin/rails stripe:setup.") if missing.any?

      prices = found.map { from_stripe(it) }
      prices.sort_by { |p| [p.interval == "year" ? 0 : 1, p.unit_amount] }
    end

    def fetch_one(price_id)
      return nil unless configured?

      stripe_price = Stripe::Price.retrieve(price_id)
      from_stripe(stripe_price)
    rescue Stripe::StripeError => e
      Rails.logger.error("Failed to fetch Stripe price #{price_id}: #{e.message}")
      nil
    end

    def from_stripe(stripe_price)
      new(
        id: stripe_price.id,
        unit_amount: stripe_price.unit_amount,
        currency: stripe_price.currency.upcase,
        interval: stripe_price.recurring&.interval || "one_time",
        product_id: stripe_price.product,
        active: stripe_price.active,
        nickname: stripe_price.nickname
      )
    end
  end
end
