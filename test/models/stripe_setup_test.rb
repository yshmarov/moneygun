# frozen_string_literal: true

require "test_helper"

# Requests go through the real Stripe client to stubbed HTTP, so what is asserted
# is what Stripe would receive.
class StripeSetupTest < ActiveSupport::TestCase
  API = "https://api.stripe.com/v1"
  PLANS = { "acme_monthly" => { unit_amount: 9900, currency: "usd", interval: "month" } }.freeze

  setup do
    StripePrice.stubs(:plans).returns(PLANS)
    StripePrice.stubs(:collect_tax?).returns(false)
    @output = StringIO.new
    stub_list("products", [])
    stub_list("webhook_endpoints", [])
    stub_list("billing_portal/configurations", [{ id: "bpc_1", features: { subscription_update: { enabled: true }, customer_update: { allowed_updates: ["email"] } } }])
    stub_request(:post, "#{API}/billing_portal/configurations/bpc_1").to_return(json(id: "bpc_1"))
  end

  test "an empty account gets a product and a price with its lookup key" do
    stub_request(:get, %r{#{API}/prices}o).to_return(json(list([])), json(list([price])))
    product = stub_request(:post, "#{API}/products").with(body: hash_including("metadata" => { "app" => "moneygun" })).to_return(json(id: "prod_1"))
    created = stub_request(:post, "#{API}/prices").with(
      body: { "product" => "prod_1", "lookup_key" => "acme_monthly", "transfer_lookup_key" => "true", "unit_amount" => "9900",
              "currency" => "usd", "tax_behavior" => "exclusive", "recurring" => { "interval" => "month" } }
    ).to_return(json(price))
    run_setup

    assert_requested product
    assert_requested created
    assert_requested(:post, "#{API}/billing_portal/configurations/bpc_1",
                     body: { features: { subscription_update: { products: [{ product: "prod_1", prices: ["price_1"] }] } } })
  end

  test "a matching price is left alone" do
    stub_list("prices", [price])
    stub_product
    run_setup

    assert_not_requested :post, /prices/
    assert_not_requested :post, /products/
    assert_includes @output.string, "price_1 is up to date"
  end

  test "a price made by hand keeps its tax behavior while no tax is collected" do
    stub_list("prices", [price(tax_behavior: "inclusive")])
    stub_product(metadata: {})
    run_setup

    assert_not_requested :post, /prices/
  end

  test "collecting tax tells a price made by hand to exclude it, without a new price" do
    collect_tax
    stub_list("prices", [price(tax_behavior: "unspecified")])
    stub_product(metadata: {})
    update = stub_request(:post, "#{API}/prices/price_1").with(body: { "tax_behavior" => "exclusive" }).to_return(json(price))
    run_setup

    assert_requested update
    assert_not_requested :post, "#{API}/prices"
  end

  test "collecting tax replaces a price that includes it" do
    collect_tax
    stub_request(:get, %r{#{API}/prices}o).to_return(json(list([price(tax_behavior: "inclusive")])), json(list([price(id: "price_2")])))
    stub_product
    stub_request(:post, "#{API}/prices").to_return(json(price(id: "price_2")))
    stub_request(:post, "#{API}/prices/price_1").to_return(json(price))
    run_setup

    assert_requested :post, "#{API}/prices/price_1", body: { active: "false" }
  end

  test "a changed plan creates a price, moves the product's default and archives the old one" do
    { unit_amount: 5000, currency: "eur", recurring: { interval: "year", interval_count: 1 } }.each do |field, value|
      WebMock.reset_executed_requests!
      stub_request(:get, %r{#{API}/prices}o).to_return(json(list([price(field => value)])), json(list([price(id: "price_2")])))
      stub_product(default_price: "price_1")
      stub_request(:post, "#{API}/prices").with(body: hash_including("transfer_lookup_key" => "true")).to_return(json(price(id: "price_2")))
      stub_request(:post, "#{API}/products/prod_1").to_return(json(id: "prod_1"))
      stub_request(:post, "#{API}/prices/price_1").to_return(json(price))
      run_setup

      assert_requested :post, "#{API}/products/prod_1", body: { default_price: "price_2" }
      assert_requested :post, "#{API}/prices/price_1", body: { active: "false" }
    end
  end

  test "lookup keys used by another application on the account stop the setup" do
    stub_list("prices", [price])
    stub_product(metadata: { app: "other" })

    assert_raises(StripeSetup::Conflict) { run_setup }
    assert_not_requested :post, /.*/
  end

  test "a portal that was never saved is reported, because only the Dashboard creates the default" do
    stub_list("prices", [price])
    stub_product
    stub_list("billing_portal/configurations", [])
    run_setup

    assert_includes @output.string, "The customer portal has no settings yet"
    assert_not_requested :post, /billing_portal/
  end

  test "a portal with plan switching off is reported, not changed" do
    stub_list("prices", [price])
    stub_product
    stub_list("billing_portal/configurations", [{ id: "bpc_1", features: { subscription_update: { enabled: false } } }])
    run_setup

    assert_includes @output.string, "Customers cannot switch plans"
    assert_not_includes @output.string, "offers the current prices"
  end

  test "the webhook endpoint is created once, with its secret shown" do
    stub_list("prices", [price])
    stub_product
    created = stub_request(:post, "#{API}/webhook_endpoints").to_return(json(id: "we_1", secret: "whsec_shown_once"))
    run_setup(webhook_host: "app.example.com")

    assert_requested created
    assert_requested(:post, "#{API}/webhook_endpoints") do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      body["url"] == "https://app.example.com/pay/webhooks/stripe" && body["enabled_events"].values.sort == StripeSetup::WEBHOOK_EVENTS.sort
    end
    assert_includes @output.string, "whsec_shown_once"
  end

  test "an existing endpoint keeps its own events and gains the missing ones" do
    stub_list("prices", [price])
    stub_product
    stub_list("webhook_endpoints", [{ id: "we_1", url: "https://app.example.com/pay/webhooks/stripe", enabled_events: %w[charge.succeeded payout.paid] }])
    stub_request(:post, "#{API}/webhook_endpoints/we_1").to_return(json(id: "we_1"))
    run_setup(webhook_host: "app.example.com")

    assert_requested(:post, "#{API}/webhook_endpoints/we_1") do |request|
      Rack::Utils.parse_nested_query(request.body)["enabled_events"].values.sort == (StripeSetup::WEBHOOK_EVENTS + ["payout.paid"]).sort
    end
  end

  test "collecting tax lets customers edit their tax ID and reports what Stripe Tax is missing" do
    StripePrice.stubs(:collect_tax?).returns(true)
    stub_list("prices", [price])
    stub_product
    stub_request(:get, "#{API}/tax/settings").to_return(json(status: "pending"), json(status: "active"), json(status: "active"))
    stub_request(:get, %r{#{API}/tax/registrations}o).to_return(json(list([])), json(list([{ id: "taxreg_1" }])))
    run_setup

    assert_requested(:post, "#{API}/billing_portal/configurations/bpc_1") do |request|
      Rack::Utils.parse_nested_query(request.body).dig("features", "customer_update") ==
        { "enabled" => "true", "allowed_updates" => { "0" => "email", "1" => "address", "2" => "tax_id" } }
    end
    assert_includes @output.string, "checkout will fail"
    run_setup

    assert_includes @output.string, "no registration"
    run_setup

    assert_includes @output.string, "Stripe Tax is active"
  end

  test "the webhook endpoint asks for every event Pay handles" do
    source = File.read(File.join(Gem.loaded_specs.fetch("pay").full_gem_path, "lib/pay/stripe.rb"))
    handled = source.scan(/subscribe "stripe\.([a-z_.]+)"/).flatten - ["payment_method.card_automatically_updated"]

    assert_equal handled.sort, StripeSetup::WEBHOOK_EVENTS.sort
  end

  private

  def collect_tax
    StripePrice.stubs(:collect_tax?).returns(true)
    stub_request(:get, "#{API}/tax/settings").to_return(json(status: "pending"))
  end

  def run_setup(webhook_host: nil)
    StripeSetup.new(webhook_host:, client: Stripe::StripeClient.new("sk_test_fake"), output: @output).call
  end

  def price(attributes = {})
    { id: "price_1", object: "price", lookup_key: "acme_monthly", product: "prod_1", unit_amount: 9900, currency: "usd",
      tax_behavior: "exclusive", recurring: { interval: "month", interval_count: 1 } }.merge(attributes)
  end

  def stub_product(attributes = {})
    stub_request(:get, "#{API}/products/prod_1").to_return(json({ id: "prod_1", default_price: nil, metadata: { app: "moneygun" } }.merge(attributes)))
  end

  def stub_list(path, data)
    stub_request(:get, %r{#{API}/#{path}(\?|\z)}).to_return(json(list(data)))
  end

  def list(data)
    { object: "list", data:, has_more: false, url: "/v1/x" }
  end

  def json(body)
    { status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" } }
  end
end
