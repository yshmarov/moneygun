# Stripe Integration

Moneygun uses the [Pay](https://github.com/pay-rails/pay) gem for Stripe subscriptions.

## Configuration

### 1. Add Credentials

```bash
rails credentials:edit
```

```yaml
stripe:
  public_key: pk_test_...
  private_key: sk_test_...
  webhook_receive_test_events: true
  signing_secret:
    - whsec_...
```

### 2. Define the plans

Plans live in `config/settings.yml`, keyed by a Stripe [lookup key](https://docs.stripe.com/products-prices/manage-prices#lookup-keys). Amounts are in cents:

```yaml
shared:
  plans:
    acme_pro_monthly:
      unit_amount: 9900
      currency: usd
      interval: month
```

Start the keys with the name of your application: a key is unique in a Stripe account. Leave out `interval` for a one-time payment. One `stripe:setup` handles up to ten plans, Stripe's limit for a lookup.

### 3. Create them in Stripe

Open the [customer portal settings](https://dashboard.stripe.com/settings/billing/portal) once and save them. Then run:

```bash
bin/rails stripe:setup
```

Run it once for test mode on your machine and once for live mode on the production server, with `bin/kamal app exec --roles=web "bin/rails stripe:setup"`. It prints which mode it works in. It is safe to run again, and does only what is missing:

- creates the product and its prices, or updates them to match the settings;
- lists the current prices in the customer portal, and tells you if switching plans is turned off there;
- on the server, where `HOST` is set, creates the webhook endpoint and prints its signing secret. Stripe shows that secret once: add it to `stripe.signing_secret` in the credentials and deploy.

Until the prices exist in Stripe, the pricing page shows no plans.

### Changing a price

Edit the plan, deploy, then run `stripe:setup` again. It creates a new price, moves the lookup key to it and archives the old one. New customers pay the new price. Existing subscriptions keep billing at the archived one and still display it.

### Upgrading from `plan_price_ids`

Earlier versions listed price IDs in the settings. To keep those prices, give each one a lookup key in test and in live mode, before you deploy:

```bash
stripe prices update price_xxx -d lookup_key=acme_pro_monthly
stripe prices update price_xxx -d lookup_key=acme_pro_monthly --live
```

Then describe them under `plans:` with the same amount, currency and interval. `stripe:setup` replaces a price that differs from the settings.

## Tax and reverse charge

Prices exclude tax. To charge VAT or sales tax on top of them at checkout:

1. Set up [Stripe Tax](https://dashboard.stripe.com/settings/tax) with your business address, and [add a registration](https://dashboard.stripe.com/tax/registrations) for each place where you have to collect tax. Without the address checkout fails. Without a registration nothing is collected, and nothing tells you.
2. Set `collect_tax: true` in `config/settings.yml` and deploy.
3. Run `bin/rails stripe:setup`. It reports whether Stripe Tax is ready and lets customers edit their tax ID in the portal.

Checkout then asks for a billing address and offers a field for a VAT or tax number. Stripe calculates the tax from both. Where the reverse charge applies, such as a business in another EU country with a valid VAT number, no VAT is added and the invoice says so.

Stripe fixes whether a price includes tax, so with `collect_tax` on, `stripe:setup` sets prices to exclude it and replaces one that includes it. With it off, prices you made by hand keep their setting. Subscriptions that started before you turned tax on are not changed: see Stripe's [migration guide](https://docs.stripe.com/billing/taxes/migration). Ask a tax adviser where you need to register.

## Webhooks

### Development

Stripe webhook listener is configured in `Procfile.dev` and starts automatically with `bin/dev`:

```bash
stripe listen --forward-to localhost:3000/pay/webhooks/stripe
```

### Production

`bin/rails stripe:setup` creates the endpoint at `https://yourdomain.com/pay/webhooks/stripe` with every event Pay handles, and adds missing events when you run it again. The list is `StripeSetup::WEBHOOK_EVENTS`.

## Requiring Subscriptions

Protect routes that require an active subscription:

```ruby
class Organizations::ProjectManagement::ProjectsController < Organizations::ProjectManagement::BaseController
  before_action :require_subscription

  # ...
end
```

The `require_subscription` method is defined in `Organizations::BaseController`:

```ruby
def require_subscription
  unless Current.organization.has_access?
    flash[:alert] = "You need to subscribe to access this page."
    redirect_to organization_subscriptions_url(Current.organization)
  end
end
```

## Subscription Status

Display subscription state with the helper:

```ruby
subscription_status_label(organization)
```

Returns:

- Red indicator - No subscription
- Orange indicator - Subscription cancelled (on grace period) or payment past due
- Green indicator - Active subscription

## Failed renewal payments

A declined renewal makes Stripe mark the subscription `past_due` and retry for about two weeks before it cancels. Moneygun treats past due as subscribed during that time: `Organization#has_access?`, `Organization#subscribed?` and the `with_access` scope stay true, and checkout sends the organization to billing instead of starting a second subscription. Organization admins see a banner and a plan card that open the Stripe billing portal to update the payment method. Access ends when Stripe cancels the subscription.
