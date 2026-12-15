# frozen_string_literal: true

class UserMailerPreview < ActionMailer::Preview
  def welcome
    UserMailer.with(recipient: User.new(email: "user@example.com")).welcome
  end

  def email_changed
    UserMailer.email_changed(User.new(email: "new@example.com"), "old@example.com")
  end

  def two_factor_disabled
    UserMailer.two_factor_disabled(User.new(email: "user@example.com"))
  end
end
