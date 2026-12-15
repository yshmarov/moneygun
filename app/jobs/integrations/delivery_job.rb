# frozen_string_literal: true

class Integrations::DeliveryJob < ApplicationJob
  def perform(delivery_id)
    WebhookDelivery.find_by(id: delivery_id)&.deliver!
  end
end
