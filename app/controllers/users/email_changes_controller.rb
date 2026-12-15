# frozen_string_literal: true

class Users::EmailChangesController < ApplicationController
  rate_limit to: 10, within: 15.minutes, only: :create,
             with: -> { redirect_to edit_user_path, alert: t("users.email_changes.rate_limited") }
  # Unbounded guesses at the code would bind an address nobody proved, along
  # with every invitation sent to it. Per account too, as for sign-in codes.
  rate_limit to: 10, within: 15.minutes, only: :update, name: "ip",
             with: -> { redirect_to user_email_change_path, alert: t("users.email_changes.rate_limited") }
  rate_limit to: 10, within: 15.minutes, only: :update, name: "account", by: -> { current_user.id },
             with: -> { redirect_to user_email_change_path, alert: t("users.email_changes.rate_limited") }
  before_action -> { require_sudo(:change_email) }, only: %i[new create]
  before_action :ensure_pending_email_change, only: %i[show update]

  layout "centered", only: :show

  def show; end
  def new; end

  def create
    new_email = params.expect(:email)&.strip&.downcase

    if new_email == current_user.email
      redirect_to edit_user_path, alert: t("users.email_changes.same_email")
    elsif (error = email_validation_error(new_email))
      redirect_to edit_user_path, alert: error
    else
      magic_link = current_user.send_magic_link(for: :email_change, new_email: new_email)
      write_pending_email_change_token(magic_link)
      serve_development_magic_link(magic_link)
      redirect_to user_email_change_path
    end
  end

  def update
    previous_email = current_user.confirm_email_change!(params.expect(:code), new_email: pending_email_change, keeping: Current.session)

    if previous_email
      clear_pending_email_change_token
      # The old inbox is the owner's only alarm if a hijacked session moved the account away.
      UserMailer.with(recipient: current_user).email_changed(current_user, previous_email).deliver_later
      redirect_to user_path, notice: t("users.email_changes.success")
    else
      redirect_to user_email_change_path, alert: t("users.email_changes.invalid_code")
    end
  rescue ActiveRecord::RecordInvalid
    # Someone else took the address since the code was sent; the code stays valid.
    redirect_to edit_user_path, alert: t("users.email_changes.email_taken")
  end

  private

  def ensure_pending_email_change
    redirect_to edit_user_path if pending_email_change.blank?
  end

  def write_pending_email_change_token(magic_link)
    cookies.encrypted[:pending_email_change_token] = {
      value: email_change_verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at),
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?,
      expires: magic_link.expires_at
    }
  end

  def pending_email_change
    email_change_verifier.verified(cookies.encrypted[:pending_email_change_token])
  end
  helper_method :pending_email_change

  def clear_pending_email_change_token
    cookies.delete(:pending_email_change_token)
  end

  def email_change_verifier
    Rails.application.message_verifier(:pending_email_change)
  end

  def email_validation_error(email)
    return t("users.email_changes.sso_domain_required") if leaves_enforced_sso_domain?(email)
    return t("users.email_changes.sso_domain_of_other_organization") if enters_other_organizations_sso_domain?(email)
    return t("users.email_changes.email_taken") if User.exists?(email: email)

    test_user = User.new(email: email)
    test_user.validate
    test_user.errors.full_messages_for(:email).first
  end

  # Enforcement keys on the address, so moving it out of the IdP's domains would
  # turn an account its organization keeps behind SSO back into a magic-link one.
  def leaves_enforced_sso_domain?(email)
    connection = SsoConnection.enforced_for_email(current_user.email)
    connection.present? && !connection.asserts_email?(email)
  end

  # The session would end at the next request, and that organization's IdP
  # admits only its own members, so the account would have no way back in.
  def enters_other_organizations_sso_domain?(email)
    connection = SsoConnection.enforced_for_email(email)
    connection.present? && !current_user.memberships.active.exists?(organization: connection.organization)
  end
end
