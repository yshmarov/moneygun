# frozen_string_literal: true

class UserMailer < ApplicationMailer
  def email_changed(user, previous_email)
    @user = user
    @previous_email = previous_email
    mail(to: previous_email, subject: t(".subject"))
  end
end
