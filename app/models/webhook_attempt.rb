# frozen_string_literal: true

class WebhookAttempt < ApplicationRecord
  validates :number, presence: true
  belongs_to :webhook_delivery
end
