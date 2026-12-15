# frozen_string_literal: true

module Organization::TwoFactorRequirement
  extend ActiveSupport::Concern

  # A bearer token carries no session, so only the member's own second factor counts.
  def two_factor_satisfied_by?(user, session: nil)
    !require_two_factor? || user.two_factor_enabled? || signed_in_through_own_identity_provider?(user, session)
  end

  # An admin without it would be the first one sent to set it up.
  def two_factor_requirement_available_to?(user)
    require_two_factor? || user.two_factor_enabled?
  end

  def memberships_without_two_factor
    memberships.active.joins(:user).where(users: { otp_enabled_at: nil }).includes(:user).order("users.email")
  end

  private

  # The organization chose its identity provider to run sign-in, and with it
  # whatever MFA that provider demands. Another organization's provider vouches
  # for nothing here.
  def signed_in_through_own_identity_provider?(user, session)
    return false unless session&.user_id == user.id && session.authentication["method"] == "sso"

    connection = sso_connection
    connection.present? && session.authentication["connection_id"] == connection.id &&
      SsoConnection.enabled.for_domain(SsoConnection.domain_for(user.email)).exists?(id: connection.id)
  end
end
