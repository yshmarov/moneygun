# frozen_string_literal: true

# Housekeeping for the API and webhooks: re-enqueue failure alerts that were
# saved but never queued, and expire idempotency keys.
class Integrations::UpkeepJob < ApplicationJob
  def perform
    Organization.kept.where(id: WebhookEndpoint.select(:organization_id)).find_each do |organization|
      next unless Integrations.enabled?(organization)

      organization.webhook_endpoints.where.not(failure_alert_id: nil).where(failure_alert_enqueued_at: nil).find_each(&:enqueue_failure_alert)
    end
    Integrations::IdempotencyKey.where(created_at: ...Integrations::IdempotencyKey::RETENTION.ago).delete_all
  end
end
