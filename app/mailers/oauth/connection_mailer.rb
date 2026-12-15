# frozen_string_literal: true

class Oauth::ConnectionMailer < ApplicationMailer
  helper IntegrationsHelper

  def created
    @recipient = params[:recipient]
    @connection = params[:connection]

    mail(to: @recipient.email, subject: t(".subject", site: Mcp.site_name))
  end
end
