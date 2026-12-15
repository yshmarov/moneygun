# frozen_string_literal: true

module Integrations::WebhookRepresentation
  WRITABLE = { "name" => [String], "url" => [String], "enabled" => [TrueClass, FalseClass], "events" => [Array] }.freeze

  def self.call(endpoint, secret: nil)
    {
      id: endpoint.to_param,
      name: endpoint.name,
      url: endpoint.url,
      enabled: endpoint.enabled?,
      events: endpoint.events,
      failing_since: endpoint.failure_started_at&.utc&.iso8601,
      created_at: endpoint.created_at.utc.iso8601,
      updated_at: endpoint.updated_at.utc.iso8601
    }.tap { it[:secret] = secret if secret }
  end

  def self.delivery(delivery, endpoint)
    scheduled = delivery.pending? && delivery.generation == endpoint.generation
    {
      id: delivery.to_param,
      event_id: delivery.integration_event.to_param,
      event_type: delivery.integration_event.event_type,
      status: delivery.status,
      attempts: delivery.attempts,
      response_code: delivery.response_code,
      error_code: delivery.error_code,
      created_at: delivery.created_at.utc.iso8601,
      delivered_at: delivery.delivered_at&.utc&.iso8601,
      next_attempt_at: (delivery.next_attempt_at.utc.iso8601 if scheduled)
    }
  end
end
