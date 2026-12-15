# frozen_string_literal: true

# Housekeeping for the API. Later integration phases add their own steps here.
class Integrations::UpkeepJob < ApplicationJob
  def perform
    Integrations::IdempotencyKey.where(created_at: ...Integrations::IdempotencyKey::RETENTION.ago).delete_all
  end
end
