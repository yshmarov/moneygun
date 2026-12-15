# frozen_string_literal: true

class UserMailerPreview < ActionMailer::Preview
  def email_changed
    UserMailer.email_changed(User.new(email: "new@example.com"), "old@example.com")
  end
end
