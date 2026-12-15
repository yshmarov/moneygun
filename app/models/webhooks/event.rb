# frozen_string_literal: true

module Webhooks::Event
  extend ActiveSupport::Concern

  TEST_TYPE = "webhook.test"
  RETENTION = 30.days

  included do
    belongs_to :owner, polymorphic: true, foreign_key: :organization_id
    has_many :webhook_deliveries, dependent: :delete_all
    encrypts :data, deterministic: false
    validates :event_type, inclusion: { in: ->(_) { WebhookEndpoint.event_types + [TEST_TYPE] } }
    after_create_commit :enqueue_dispatch
  end

  def payload
    { id: to_param, type: event_type, created_at: created_at.utc.iso8601, data: }.to_json
  end

  def dispatch!
    return unless WebhookEndpoint.enabled_for?(owner)

    with_lock do
      return if dispatched_at?

      owner.webhook_endpoints.where(enabled: true).where(created_at: ..created_at).find_each do |endpoint|
        next unless endpoint.events.include?(event_type) && endpoint.authorized_for?(self)

        endpoint.webhook_deliveries.create_or_find_by!(integration_event: self) do |delivery|
          delivery.generation = endpoint.generation
          delivery.next_attempt_at = Time.current
        end
      end
      update!(dispatched_at: Time.current)
    end
  end

  private

  def enqueue_dispatch
    Integrations::DispatchJob.perform_later(id)
  rescue StandardError
    # The recurring dispatcher recovers persisted events if enqueueing fails.
    Rails.logger.warn("Integration event #{id} awaits dispatch")
  end
end
