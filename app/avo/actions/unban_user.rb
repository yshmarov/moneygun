# frozen_string_literal: true

class Avo::Actions::UnbanUser < Avo::BaseAction
  self.name = "Unban"
  self.message = "Unban the selected user(s). They will be able to sign in again."
  self.confirm_button_label = "Unban"

  def handle(query:, **)
    users = query.select(&:banned?)
    users.each(&:unban!)
    succeed "Unbanned #{users.size} user(s)."
  end
end
