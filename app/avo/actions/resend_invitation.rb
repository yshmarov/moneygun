# frozen_string_literal: true

class Avo::Actions::ResendInvitation < Avo::BaseAction
  self.name = "Resend"
  self.message = "Email the invitation again and give it another 14 days."
  self.confirm_button_label = "Resend"

  def handle(query:, **)
    # Admin::Invitation#to_param is the id; the emailed link must be built from the token.
    resent, cooling = Invitation.where(id: query.map(&:id)).partition(&:resendable?)
    resent.each(&:resend!)

    message = "Resent #{resent.size} invitation(s)."
    message += " #{cooling.size} were sent less than 2 minutes ago and were skipped." if cooling.any?
    succeed message
  end
end
