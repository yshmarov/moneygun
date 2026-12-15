# frozen_string_literal: true

# An organization token belongs to the organization, not to whoever created it,
# so automations keep working through staff changes. It has no role: its
# scopes alone decide what it may do, across all of the organization's data.
class Organization::AccessToken < ApplicationRecord
  # Rename for your app: see User::AccessToken::PREFIX.
  PREFIX = "mg_oat_"
  # Personal-only scopes (organizations:create, invitations:respond) are absent, and so is
  # projects:write: a project belongs to the membership that made it, which a token has none of.
  SCOPES = %w[projects:read members:read members:write audit_log:read billing:read billing:write organizations:write].freeze
  self.table_name = "organization_access_tokens"

  include ApiCredential

  belongs_to :organization
  attr_readonly :organization_id

  def refusal_code
    super || ("unavailable" if organization.deleted?)
  end

  def credential_type = "organization"

  def permits?(organization)
    usable? && organization_id == organization.id
  end

  private

  def audit_organization = organization
  def active_limit_owner = organization
  def active_limit_scope = { organization_id: }
end
