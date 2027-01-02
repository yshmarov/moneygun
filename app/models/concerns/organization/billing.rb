# frozen_string_literal: true

module Organization::Billing
  extend ActiveSupport::Concern

  included do
    pay_customer default_payment_processor: :stripe, stripe_attributes: :stripe_attributes

    scope :with_access, -> { subscribed.or(kept.where(admin_granted_access: true)) }
  end

  class_methods do
    def subscribed
      kept.where(id: access_subscriptions.select("pay_customers.owner_id"))
    end

    private

    def access_subscriptions
      Pay::Subscription.active.or(Pay::Subscription.past_due).for_name(Pay.default_product_name)
                       .joins(:customer)
                       .where(pay_customers: { owner_type: "Organization", deleted_at: nil })
    end
  end

  def stripe_attributes(pay_customer)
    {
      metadata: {
        pay_customer_id: pay_customer.id,
        organization_id: id
      }
    }
  end

  def pay_should_sync_customer?
    super || saved_change_to_owner_id?
  end

  def trial_days
    Rails.application.config_for(:settings)[:free_trial_days].to_i
  end

  # Includes active, trialing, grace period, past due, and admin-granted access.
  # Use for gating access to features.
  # rubocop:disable-next Naming/PredicatePrefix
  def has_access?
    admin_granted_access? || subscribed?
  end

  # Past due stays subscribed: Stripe keeps retrying a declined renewal for
  # about two weeks before it cancels, and cutting access on the first decline
  # locks customers out while the card might still go through.
  def subscribed?
    return false unless payment_processor

    payment_processor.subscribed? || past_due?
  end

  def past_due?
    return false unless payment_processor

    payment_processor.subscriptions.for_name(Pay.default_product_name).past_due.exists?
  end

  def active_subscription?
    return false unless payment_processor

    subscription = payment_processor.subscription
    subscription.present? && subscription.ends_at.nil?
  end

  def complimentary_access?
    admin_granted_access? && !active_subscription?
  end

  def trial_eligible?
    return false if has_access? || !trial_days.positive?

    payment_processor.nil? || payment_processor.subscription.nil?
  end

  delegate :email, to: :owner
end
