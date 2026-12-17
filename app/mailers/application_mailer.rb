# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  # A Laravel Cloud email resource names its verified sender in MAIL_FROM_ADDRESS.
  email = ENV["MAIL_FROM_ADDRESS"].presence || Rails.application.config_for(:settings).dig(:site, :email)
  name = Rails.application.config_for(:settings).dig(:site, :name)

  default from: email_address_with_name(email, name),
          "Auto-Submitted" => "auto-generated",
          "X-Auto-Response-Suppress" => "All"
  layout "mailer"

  prepend_view_path "app/views/mailers"

  # Without this, mail speaks the language of whoever's request or job sent it:
  # a colleague's, or the default from a scheduled job. Name the reader with
  # `Mailer.with(recipient: user_or_invitation)`; sign-in codes also pass
  # `requested_in:` because the reader asked for them in that language.
  around_action :use_recipient_locale

  private

  def use_recipient_locale(&)
    recipient = params&.dig(:recipient)
    locale = recipient ? recipient.mail_locale(requested_in: params[:requested_in]) : I18n.locale
    I18n.with_locale(locale, &)
  end
end
