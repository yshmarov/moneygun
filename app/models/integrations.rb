# frozen_string_literal: true

# The API and the integrations built on it (webhooks, assistant connections).
# Everything outside this module asks it, not Flipper, whether they may run.
module Integrations
  # Bad client input, answered with 400. Kept apart so our own bugs still raise.
  class InvalidRequest < StandardError; end

  # What a paused endpoint tells a client to wait, in seconds.
  RETRY_AFTER = 5.minutes.to_i.to_s.freeze

  # The flags stop things. With none set everything runs, so a missing flag row
  # can never switch a released feature off.
  def self.paused?
    Flipper.enabled?(:integrations_paused)
  end

  # One organization, listed in Flipper as Organization;<id>. A list of its own:
  # restoring a paused flag deletes that flag's entries.
  def self.blocked?(organization)
    Flipper.enabled?(:integrations_blocked, organization)
  end

  # The one gate every integration passes: API requests, new credentials, and
  # anything later phases add (webhook delivery, assistant connections).
  def self.enabled?(organization)
    organization.present? && !organization.deleted? && !paused? && !blocked?(organization)
  end

  # Events are only worth recording while something will receive them.
  def self.delivering?(organization)
    enabled?(organization) && organization.webhook_endpoints.exists?(enabled: true)
  end

  # Enabled, and the organization has accepted the agreement that covers API access.
  def self.ready?(organization)
    enabled?(organization) && agreement_accepted?(organization)
  end

  # Same rule as the browser: an organization must have accepted the current DPA.
  def self.agreement_accepted?(organization)
    Agreements.pending_version("organization_dpa", subject: organization).nil?
  end

  # May this person create a personal token? Enforced single sign-on governs how
  # people sign in to the browser, not tokens: SCIM or an admin ending the
  # membership is what stops a token.
  def self.available_to?(user)
    user&.can_authenticate? && user.memberships.active.includes(:organization).any? { enabled?(it.organization) }
  end

  # People who still hold tokens can always see (and revoke) them.
  def self.tokens_visible_to?(user)
    user.access_tokens.exists? || available_to?(user)
  end

  # Admins see the settings screens while the organization is enabled, or while
  # anything remains there to revoke.
  def self.organization_settings_visible_to?(membership)
    return false unless membership&.admin?

    organization = membership.organization
    enabled?(organization) || organization.access_tokens.exists? || organization.webhook_endpoints.exists?
  end

  def self.audit!(action, organization: Current.organization, actor: Current.audit_actor || Current.user, **metadata)
    AuditLog.log!(organization:, actor:, action:, mini_app: "organization", actor_kind: audit_actor_kind, metadata:)
  end

  def self.audit_actor_kind
    Current.actor_kind.presence || (if Current.membership
                                      "member"
                                    else
                                      (Current.user ? "user" : "system")
                                    end)
  end
end
