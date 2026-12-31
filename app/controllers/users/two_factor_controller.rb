# frozen_string_literal: true

class Users::TwoFactorController < ApplicationController
  rate_limit to: 20, within: 10.minutes, only: :create, name: "ip",
             with: -> { redirect_to new_user_two_factor_path, alert: t("users.two_factor.rate_limited") }
  rate_limit to: 10, within: 10.minutes, only: :create, name: "account", by: -> { current_user&.id },
             with: -> { redirect_to new_user_two_factor_path, alert: t("users.two_factor.rate_limited") }
  rate_limit to: 20, within: 10.minutes, only: :destroy, name: "disable_ip",
             with: -> { redirect_to user_path, alert: t("users.two_factor.rate_limited") }
  rate_limit to: 10, within: 10.minutes, only: :destroy, name: "disable_account", by: -> { current_user&.id },
             with: -> { redirect_to user_path, alert: t("users.two_factor.rate_limited") }
  # The setup secret and backup codes must not come back from a browser cache
  # or a Turbo snapshot once the session has ended.
  before_action :no_store
  before_action :redirect_if_two_factor_enabled, only: :new
  before_action -> { require_sudo(:enable_two_factor) }, only: %i[new create]

  def show
    @backup_codes = session.delete(:two_factor_backup_codes)
    return redirect_to user_path unless @backup_codes

    @done_path = session.delete(OrganizationTwoFactor::RETURN_TO_KEY) || user_path
  end

  def new
    @otp_secret = session[:otp_setup_secret] ||= ROTP::Base32.random
    @otp_uri = current_user.otp_provisioning_uri(@otp_secret)
    @qr_code = RQRCode::QRCode.new(@otp_uri)
  end

  def edit
    return redirect_to user_path unless current_user.two_factor_enabled?

    @required_by = current_user.organizations_requiring_two_factor.pluck(:name)
  end

  def create
    secret = session[:otp_setup_secret]
    return redirect_to user_path unless secret

    totp = ROTP::TOTP.new(secret)
    if totp.verify(params.dig(:two_factor, :code).to_s, drift_behind: User::TwoFactor::DRIFT_SECONDS, drift_ahead: User::TwoFactor::DRIFT_SECONDS)
      session.delete(:otp_setup_secret)
      session[:two_factor_backup_codes] = current_user.enable_two_factor!(secret)
      redirect_to user_two_factor_path
    else
      redirect_to new_user_two_factor_path, alert: t("users.two_factor.invalid_code")
    end
  end

  def destroy
    required_by = current_user.organizations_requiring_two_factor.pluck(:name)
    if required_by.any?
      redirect_to user_path, alert: t("users.two_factor.edit.required_by", organizations: required_by.to_sentence)
    elsif current_user.two_factor_enabled? && current_user.verify_otp(params.dig(:two_factor, :code))
      current_user.disable_two_factor!
      # Like an email change, the inbox is the owner's alarm if a hijacked session did this.
      UserMailer.with(recipient: current_user).two_factor_disabled(current_user).deliver_later
      redirect_to user_path
    else
      AuditLog.log_for_memberships!(current_user.memberships.active, action: "user.two_factor_failed")
      redirect_to user_path, alert: t("users.two_factor.invalid_code")
    end
  end

  private

  def redirect_if_two_factor_enabled
    redirect_to user_path if current_user.two_factor_enabled?
  end
end
