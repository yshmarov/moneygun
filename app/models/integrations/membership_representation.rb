# frozen_string_literal: true

module Integrations::MembershipRepresentation
  def self.call(membership)
    {
      id: membership.to_param,
      name: membership.display_name,
      email: membership.user.display_email,
      role: membership.role,
      owner: membership.owner?,
      active: membership.active?,
      created_at: membership.created_at.utc.iso8601,
      deactivated_at: membership.deactivated_at&.utc&.iso8601
    }
  end

  def self.received_invitation(invitation)
    invitation(invitation).except(:email, :last_sent_at).merge(organization: { id: invitation.organization.to_param, name: invitation.organization.name })
  end

  # Invitation#to_param is its acceptance token, so the API never uses it.
  def self.invitation(invitation)
    {
      id: Invitation.encode_id(invitation.id),
      email: invitation.email,
      role: invitation.role,
      expires_at: invitation.expires_at.utc.iso8601,
      last_sent_at: invitation.last_sent_at&.utc&.iso8601,
      created_at: invitation.created_at.utc.iso8601
    }
  end
end
