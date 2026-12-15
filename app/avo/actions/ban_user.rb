# frozen_string_literal: true

class Avo::Actions::BanUser < Avo::BaseAction
  self.name = "Ban"
  self.message = "Ban the selected user(s). Banned users cannot sign in; their active sessions are terminated."
  self.confirm_button_label = "Ban"

  def handle(query:, **)
    banned = query.reject(&:banned?)
    banned.each(&:ban!)
    succeed "Banned #{banned.size} user(s)."
  end
end
