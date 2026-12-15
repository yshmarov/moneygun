# frozen_string_literal: true

require "test_helper"

class Users::TwoFactorControllerTest < ActionDispatch::IntegrationTest
  test "requires a fresh sudo session before setup" do
    sign_in users(:one)

    get new_user_two_factor_path

    assert_redirected_to new_sudo_path
  end

  test "shows setup after sudo verification" do
    user = users(:one)
    sign_in user
    authenticate_sudo user

    get new_user_two_factor_path

    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end

  test "turning two-factor off tells the account owner by email" do
    user = users(:one)
    secret = ROTP::Base32.random
    user.enable_two_factor!(secret)
    sign_in user

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      delete user_two_factor_path, params: { two_factor: { code: ROTP::TOTP.new(secret).now } }
    end

    assert_not user.reload.two_factor_enabled?
    notice = ActionMailer::Base.deliveries.find { |mail| mail.to == [user.email] }

    assert notice, "the account owner should be told 2FA was turned off"
    assert_equal I18n.t("user_mailer.two_factor_disabled.subject"), notice.subject
  end

  test "a wrong code leaves two-factor on and sends no email" do
    user = users(:one)
    user.enable_two_factor!(ROTP::Base32.random)
    sign_in user

    assert_no_enqueued_emails do
      delete user_two_factor_path, params: { two_factor: { code: "000000" } }
    end

    assert_predicate user.reload, :two_factor_enabled?
  end
end
