# frozen_string_literal: true

class SessionsController < ApplicationController
  include BrowserCheck

  require_unauthenticated_access except: :destroy
  skip_before_action :require_user_terms, :require_onboarding, only: :destroy
  invisible_captcha only: :create
  require_browser_check only: :create
  # Per-email bounds the mail one inbox can be made to receive, regardless of source IP.
  rate_limit to: 10, within: 3.minutes, only: :create, name: "ip",
             with: -> { redirect_to new_session_path, alert: t("shared.errors.rate_limit") }
  rate_limit to: 5, within: 15.minutes, only: :create, name: "email",
             by: -> { params[:email_address].to_s.strip.downcase.presence || request.remote_ip },
             with: -> { show_code_form_without_sending }

  # A stale login tab or cleared cookies submits without a valid CSRF token. Send
  # the visitor back to a fresh form with their email prefilled instead of failing.
  rescue_from ActionController::InvalidAuthenticityToken do
    session[:prefill_email_address] = params[:email_address].to_s.strip.presence
    redirect_to new_session_path(CampaignAttribution.from(params)), alert: t("shared.errors.session_expired")
  end

  layout "centered"

  def new
    @campaign_attribution = CampaignAttribution.from(params)
    @prefill_email_address = params[:email_address].presence || session.delete(:prefill_email_address) || cookies.encrypted[:remembered_email]
  end

  def create
    if SsoConnection.enforced_for_email(email_address)
      redirect_to new_sso_path(email_address: email_address)
      return
    end

    user = User.find_by(email: email_address)

    if user.nil?
      sign_up_with_magic_link
    elsif user.can_authenticate?
      redirect_to_session_magic_link user.send_magic_link
    else
      redirect_to_fake_session_magic_link email_address
    end
  end

  def destroy
    terminate_session

    respond_to do |format|
      format.html { redirect_to new_session_path }
      format.json { head :no_content }
    end
  end

  private

  def email_address
    params.expect(:email_address).strip.downcase
  end

  def browser_check_failed
    session[:prefill_email_address] = params[:email_address].to_s.strip.presence
    redirect_to new_session_path(CampaignAttribution.from(params)), alert: t("shared.browser_check.retry")
  end

  # Past the per-inbox cap nothing more is sent, but a stranger spending it must
  # not keep the owner out: the newest code already in their inbox still works
  # for the whole window.
  def show_code_form_without_sending
    address = params[:email_address].to_s.strip.downcase.presence
    return redirect_to new_session_path, alert: t("shared.errors.rate_limit") unless address
    return redirect_to new_sso_path(email_address: address) if SsoConnection.enforced_for_email(address)

    flash[:alert] = t("sessions.create.codes_recently_sent")
    redirect_to_fake_session_magic_link(address)
  end

  def sign_up_with_magic_link
    user = User.new(email: email_address, campaign_attribution: CampaignAttribution.from(params))

    if user.save
      redirect_to_session_magic_link user.send_magic_link(for: :sign_up)
    else
      redirect_to_fake_session_magic_link email_address
    end
  end
end
