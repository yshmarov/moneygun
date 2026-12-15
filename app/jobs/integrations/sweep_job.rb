# frozen_string_literal: true

class Integrations::SweepJob < ApplicationJob
  def perform
    owners.each do |owner|
      next unless WebhookEndpoint.enabled_for?(owner)

      IntegrationEvent.where(owner:, dispatched_at: nil).find_each { Integrations::DispatchJob.perform_later(it.id) }
      WebhookDelivery.where(webhook_endpoint: WebhookEndpoint.where(owner:)).due.find_each do |delivery|
        Integrations::DeliveryJob.perform_later(delivery.id)
      end
    end
    IntegrationEvent.where(created_at: ...IntegrationEvent::RETENTION.ago).delete_all
  end

  private

  def owners
    WebhookEndpoint.select(:owner_type, :organization_id).distinct.preload(:owner).filter_map(&:owner)
  end
end
