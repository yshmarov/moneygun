# frozen_string_literal: true

# Holds no application rules, so it can move into a gem. The including model
# supplies `event_types` and `user_agent`, may switch delivery off per owner with
# `enabled_for?`, and reacts to failures in `failure_started` / `failure_cleared`.
module Webhooks::Endpoint
  extend ActiveSupport::Concern

  included do
    # The column keeps its organization name until extraction: renaming it would
    # break the old release that still serves requests while a deploy migrates.
    belongs_to :owner, polymorphic: true, foreign_key: :organization_id
    has_many :webhook_deliveries, dependent: :delete_all
    encrypts :secret, :url
    validates :secret, presence: true
    validates :name, presence: true, length: { maximum: 100 }
    validates :url, presence: true, length: { maximum: 2000 }
    validate :valid_destination
    validate :valid_events
    attr_readonly :owner_type, :organization_id
    before_validation :generate_secret, on: :create
    before_update :advance_generation
  end

  class_methods do
    def event_types = []
    def enabled_for?(_owner) = true
    def user_agent = "Webhooks/1.0"
  end

  def authorized_for?(event)
    enabled? && self.class.enabled_for?(owner) && event.owner == owner
  end

  def rotate_secret!
    generate_secret
    save!
  end

  def record_delivery_result!(delivery)
    with_lock do
      return unless delivery.webhook_endpoint_id == id && generation == delivery.generation

      if delivery.delivered? && failure_started_at?
        clear_failure
        save!
      elsif delivery.failed? && !failure_started_at?
        self.failure_started_at = Time.current
        failure_started
        save!
      end
    end
  end

  private

  def failure_started; end
  def failure_cleared; end

  def clear_failure
    force_clear :failure_started_at
    failure_cleared
  end

  # An editor may have loaded before a worker recorded the failure.
  def force_clear(*attributes)
    attributes.each do |attribute|
      attribute_will_change!(attribute.to_s)
      self[attribute] = nil
    end
  end

  def generate_secret
    self.secret = "whsec_#{Base64.strict_encode64(SecureRandom.bytes(32))}"
  end

  def advance_generation
    return unless changes.keys.intersect?(%w[url secret events enabled])

    self.generation = self.class.lock.find(id).generation + 1
    clear_failure
  end

  def valid_destination
    Webhooks::Transport.validate_url!(url)
  rescue Webhooks::Transport::UnsafeDestination
    errors.add(:url, :invalid)
  end

  def valid_events
    errors.add(:events, :invalid) unless events.present? && (events - self.class.event_types).empty?
  end
end
