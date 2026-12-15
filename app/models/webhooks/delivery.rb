# frozen_string_literal: true

# Each attempt publishes "deliver.webhooks" with the queue delay, attempt
# number, response code and error, for the host to measure.
module Webhooks::Delivery
  extend ActiveSupport::Concern

  RETRIES = [1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours, 24.hours].freeze

  included do
    validates :generation, :next_attempt_at, presence: true
    belongs_to :webhook_endpoint
    belongs_to :integration_event
    validate :same_owner
    has_many :webhook_attempts, dependent: :delete_all
    enum :status, %w[pending delivering delivered failed cancelled].index_by(&:itself)

    scope :due, -> { where(status: "pending", next_attempt_at: ..Time.current).or(where(status: "delivering", locked_at: ...2.minutes.ago)) }
    after_save_commit :enqueue_delivery, if: :pending?
  end

  def deliver!
    return unless WebhookEndpoint.enabled_for?(webhook_endpoint.owner)
    return unless claim!

    endpoint = webhook_endpoint.reload
    event = integration_event
    unless endpoint.generation == generation && endpoint.authorized_for?(event)
      cancel!
      return
    end
    code = error = nil
    ActiveSupport::Notifications.instrument("deliver.webhooks", queue_delay: @queue_delay, attempt: @attempt_number) do |measurement|
      code = measurement[:code] = Webhooks::Transport.new(endpoint).deliver(event.payload, event_id: event.to_param)
    rescue Webhooks::Transport::UnsafeDestination
      error = measurement[:error] = "unsafe_destination"
    rescue Webhooks::Transport::DeliveryError
      error = measurement[:error] = "connection_failed"
    end
    finish!(code:, error:, permanent: error == "unsafe_destination")
  end

  # Fixing the URL or secret cancels deliveries still in backoff, so those must
  # stay retryable or the fix loses their events.
  def retryable?
    failed? || cancelled?
  end

  def retry_delivery!
    with_lock do
      return unless retryable?

      # Retrying usually follows fixing the URL or secret, which advances the generation.
      update!(status: "pending", attempts: 0, generation: webhook_endpoint.generation, next_attempt_at: Time.current, error_code: nil)
    end
  end

  private

  def same_owner
    return unless webhook_endpoint && integration_event

    errors.add(:integration_event, :same_organization) unless integration_event.owner_type == webhook_endpoint.owner_type && integration_event.organization_id == webhook_endpoint.organization_id
  end

  def enqueue_delivery
    Integrations::DeliveryJob.set(wait_until: next_attempt_at).perform_later(id)
  rescue StandardError
    Rails.logger.warn("Webhook delivery awaits dispatch")
  end

  def claim!
    with_lock do
      return false unless (pending? && next_attempt_at <= Time.current) || (delivering? && locked_at < 2.minutes.ago)

      @queue_delay = [Time.current - (delivering? ? locked_at + 2.minutes : next_attempt_at), 0].max
      update!(status: "delivering", locked_at: Time.current, attempts: attempts + 1)
      @attempt_number = attempts
    end
    true
  end

  def cancel!
    lease = [attempts, locked_at]
    with_lock do
      update!(status: "cancelled", locked_at: nil) if delivering? && [attempts, locked_at] == lease
    end
  end

  def finish!(code: nil, error: nil, permanent: false)
    success = code&.between?(200, 299)
    delay = RETRIES[attempts - 1]
    lease = [attempts, locked_at]
    with_lock do
      webhook_attempts.create!(number: webhook_attempts.maximum(:number).to_i + 1, response_code: code, error_code: error)
      # A resumed worker must not overwrite the worker that recovered its lease.
      return unless delivering? && [attempts, locked_at] == lease

      update!(status: if success
                        "delivered"
                      else
                        (permanent || delay.nil? ? "failed" : "pending")
                      end,
              response_code: code, error_code: error, delivered_at: success ? Time.current : nil,
              next_attempt_at: Time.current + (delay || 0), locked_at: nil)
      webhook_endpoint.record_delivery_result!(self) if delivered? || failed?
    end
  end
end
