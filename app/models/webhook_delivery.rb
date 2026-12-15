# frozen_string_literal: true

class WebhookDelivery < ApplicationRecord
  include Webhooks::Delivery
end
