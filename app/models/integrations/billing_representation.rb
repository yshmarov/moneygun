# frozen_string_literal: true

# Read from Pay's synced records, never from Stripe, so polling costs no Stripe call.
module Integrations::BillingRepresentation
  def self.call(organization)
    subscription = organization.payment_processor&.subscription
    {
      access: organization.has_access?,
      complimentary: organization.complimentary_access?,
      subscription: subscription && {
        status: subscription.status,
        interval: subscription.object&.dig("items", "data", 0, "price", "recurring", "interval"),
        current_period_end: subscription.current_period_end&.utc&.iso8601,
        ends_at: subscription.ends_at&.utc&.iso8601,
        trial_ends_at: subscription.trial_ends_at&.utc&.iso8601
      }
    }
  end
end
