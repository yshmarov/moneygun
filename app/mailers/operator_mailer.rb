# frozen_string_literal: true

# Plain English notes to whoever runs the application. OperatorAlert writes them.
class OperatorMailer < ApplicationMailer
  def alert(subject:, lines:, url:)
    @lines = lines
    @url = url
    mail(to: OperatorAlert.recipient, subject: "[#{Rails.application.config_for(:settings).dig(:site, :name)}] #{subject}")
  end
end
