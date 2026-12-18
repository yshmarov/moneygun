# frozen_string_literal: true

# Laravel Cloud's email resource sends through Resend and injects
# RESEND_API_KEY, with the verified sender as MAIL_FROM_ADDRESS
# (ApplicationMailer). With the key set, production delivers through Resend;
# without it, the SMTP settings in config/environments/production.rb apply.
if Rails.env.production? && ENV["RESEND_API_KEY"].present?
  Resend.api_key = ENV.fetch("RESEND_API_KEY")
  ActiveSupport.on_load(:action_mailer) { self.delivery_method = :resend }
end
