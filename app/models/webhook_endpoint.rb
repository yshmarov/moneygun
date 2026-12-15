# frozen_string_literal: true

# An HTTPS destination an organization registers for its events. The generic
# mechanics (signing, generations, failure health) live in Webhooks::Endpoint;
# this class holds Moneygun's rules. To add an event type, list it in EVENTS (and
# in config/openapi.json), then record it with `organization.integration_events.create!`.
class WebhookEndpoint < ApplicationRecord
  include Webhooks::Endpoint

  MAX_PER_ORGANIZATION = 10
  EVENTS = %w[project.created project.updated project.deleted].freeze

  has_many :failure_alerts, as: :record, class_name: "WebhookEndpoint::FailureNotifier", dependent: :destroy
  validate :within_organization_limit, on: :create
  after_create :audit_creation
  after_update :audit_update
  after_update_commit :enqueue_failure_alert, if: :saved_change_to_failure_alert_id?
  # An organization being deleted removes its endpoints as part of the cascade;
  # an audit row written then has nowhere to live.
  before_destroy :audit_removal, unless: :destroyed_by_association

  def self.event_types = EVENTS
  def self.enabled_for?(owner) = Integrations.enabled?(owner)
  # Apps built on Moneygun: rename this to your product.
  def self.user_agent = "Moneygun-Webhooks/1.0"

  def organization = owner

  def authorized_for?(event)
    super && Integrations.ready?(organization) && (event.event_type.in?(EVENTS) || event.event_type == Webhooks::Event::TEST_TYPE)
  end

  def failure_recipient?(user)
    user.in?(failure_recipients) && user.terms_accepted? && Integrations.ready?(organization)
  end

  def enqueue_failure_alert
    return unless failure_alert_id && !failure_alert_enqueued_at? && Integrations.enabled?(organization)

    alert = failure_alerts.find_by(id: failure_alert_id)
    return unless alert && Noticed::EventJob.perform_later(alert)

    organization.webhook_endpoints.where(id:, failure_alert_id: alert.id).update_all(failure_alert_enqueued_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  rescue StandardError
    # The integration upkeep retries the durable alert after a queue outage.
    Rails.logger.warn("Webhook failure alert awaits dispatch")
  end

  private

  def failure_started
    alert = FailureNotifier.with(record: self)
    alert.deliver(failure_recipients, enqueue_job: false)
    self.failure_alert_id = alert.id
    self.failure_alert_enqueued_at = nil
  end

  def failure_cleared
    force_clear :failure_alert_id, :failure_alert_enqueued_at
  end

  def failure_recipients
    organization.memberships.active.where(role: "admin").includes(:user).map(&:user).select(&:can_authenticate?)
  end

  def within_organization_limit
    return unless organization&.persisted?

    organization.with_lock do
      errors.add(:base, I18n.t("integrations.webhooks.limit", limit: MAX_PER_ORGANIZATION)) if organization.webhook_endpoints.count >= MAX_PER_ORGANIZATION
    end
  end

  def audit_creation
    audit("integration.webhook_created")
  end

  def audit_update
    audit("integration.webhook_updated") if saved_changes.keys.intersect?(%w[name url secret events enabled])
  end

  def audit_removal
    audit("integration.webhook_removed")
  end

  def audit(action)
    Integrations.audit!(action, organization:, endpoint_id: to_param)
  end
end
