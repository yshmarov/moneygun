# frozen_string_literal: true

# A Checkout Session a person already opened and left, so a retried API call
# hands back the same link instead of stacking up sessions.
module Integrations::CheckoutLink
  def self.find(organization, price:)
    customer = organization.payment_processor
    return if organization.subscribed? || customer&.processor_id.blank?

    sessions = Stripe::Checkout::Session.list(
      { customer: customer.processor_id, status: "open", limit: 100, expand: ["data.line_items"] },
      { stripe_account: customer.stripe_account }.compact
    )
    sessions.auto_paging_each.find do |session|
      items = session.line_items
      session.customer == customer.processor_id && session.status == "open" && session.mode == (price.one_time? ? "payment" : "subscription") &&
        session.expires_at > Time.current.to_i && session.url.present? && !items.has_more &&
        items.data.one? && items.data.first.price.id == price.id && items.data.first.quantity == 1
    end
  end
end
