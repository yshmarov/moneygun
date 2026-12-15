# frozen_string_literal: true

namespace :stripe do
  desc "Create or update the Stripe product, prices, portal choices and webhook endpoint from config/settings.yml"
  task setup: :environment do
    abort "Stripe is not configured. Add stripe.private_key to the credentials." unless StripePrice.configured?
    abort "No plans in config/settings.yml." if StripePrice.plans.empty?

    puts "Setting up Stripe in #{Pay::Stripe.private_key.include?('_live_') ? 'LIVE' : 'test'} mode"
    StripeSetup.new(webhook_host: ENV.fetch("HOST", nil)).call
  rescue StripeSetup::Conflict => e
    abort e.message
  end
end
