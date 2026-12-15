# frozen_string_literal: true

# A personal token acts as its user, with that user's live role, in every
# organization the user belongs to. Scopes only narrow what it may do there.
class User::AccessToken < ApplicationRecord
  # Apps built on Moneygun: rename the prefixes (and keep them distinct from each
  # other), then update docs/api.md and config/openapi.json. Secret scanners
  # recognise a token by its prefix.
  PREFIX = "mg_pat_"
  SCOPES = %w[projects:read projects:write members:read members:write audit_log:read billing:read billing:write organizations:write organizations:create invitations:respond].freeze
  self.table_name = "user_access_tokens"

  include ApiCredential

  belongs_to :user
  attr_readonly :user_id

  def refusal_code
    super || ("unavailable" unless user_may_use_tokens?)
  end

  def credential_type = "personal"

  def permits?(membership)
    usable? && membership.user_id == user_id
  end

  private

  # A token is not a sign-in through the identity provider an organization
  # enforces, and it outlives the provider's own account, so it stops here.
  def user_may_use_tokens?
    user.present? && user.can_authenticate? && SsoConnection.enforced_for_email(user.email).nil?
  end

  def audit_organization = nil
  def active_limit_owner = user
  def active_limit_scope = { user_id: }
end
