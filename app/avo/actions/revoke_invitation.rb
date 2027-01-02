# frozen_string_literal: true

class Avo::Actions::RevokeInvitation < Avo::BaseAction
  self.name = "Revoke"
  self.message = "Cancel the invitation. Its link stops working."
  self.confirm_button_label = "Revoke"

  def handle(query:, current_user:, **)
    revoked, expired = Invitation.where(id: query.map(&:id)).partition { |invitation| !invitation.expired? }
    revoked.each { |invitation| invitation.revoke!(actor: current_user) }

    message = "Revoked #{revoked.size} invitation(s)."
    message += " #{expired.size} had already expired." if expired.any?
    succeed message
  end
end
