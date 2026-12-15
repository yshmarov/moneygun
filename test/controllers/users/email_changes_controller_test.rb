# frozen_string_literal: true

require "test_helper"

class Users::EmailChangesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    sign_in @user
  end

  test "new requires recent authentication" do
    get new_user_email_change_path
    assert_redirected_to new_sudo_path
  end

  test "the confirmation page renders its code field" do
    magic_link = @user.send_magic_link(for: :email_change, new_email: "newemail@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at)
    )

    get user_email_change_path

    assert_response :success
    assert_select "input[name=code][autocomplete=one-time-code][inputmode=numeric][maxlength='6']"
  end

  test "valid new email sends a scoped code" do
    authenticate_sudo(@user)

    assert_difference "MagicLink.for_email_change.count", 1 do
      post user_email_change_path, params: { email: "newemail@example.com" }
    end

    assert_redirected_to user_email_change_path
    assert_equal "newemail@example.com", MagicLink.last.new_email
  end

  test "valid code updates email and revokes other sessions" do
    other_session = @user.sessions.create!(user_agent: "other", ip_address: "10.0.0.1")
    magic_link = @user.send_magic_link(for: :email_change, new_email: "newemail@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at)
    )

    patch user_email_change_path, params: { code: magic_link.code }

    assert_redirected_to user_path
    assert_equal "newemail@example.com", @user.reload.email
    assert_not Session.exists?(other_session.id)
  end

  test "a confirmed change tells the previous address" do
    previous_email = @user.email
    magic_link = @user.send_magic_link(for: :email_change, new_email: "newemail@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at)
    )

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      patch user_email_change_path, params: { code: magic_link.code }
    end

    notice = ActionMailer::Base.deliveries.find { |mail| mail.to == [previous_email] }

    assert notice, "the previous address should be told about the change"
    assert_equal I18n.t("user_mailer.email_changed.subject"), notice.subject
    assert_includes notice.text_part.body.decoded, "newemail@example.com"
  end

  test "sign-in code cannot confirm an email change" do
    sign_in_link = @user.magic_links.create!(purpose: :sign_in)
    email_change_link = @user.send_magic_link(for: :email_change, new_email: "newemail@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(email_change_link.new_email, expires_at: email_change_link.expires_at)
    )

    assert_no_enqueued_emails do
      patch user_email_change_path, params: { code: sign_in_link.code }
    end

    assert_redirected_to user_email_change_path
    assert MagicLink.exists?(sign_in_link.id)
    assert_not_equal "newemail@example.com", @user.reload.email
  end

  test "guesses at the email-change code are rate limited per account" do
    magic_link = @user.send_magic_link(for: :email_change, new_email: "newemail@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at)
    )
    Users::EmailChangesController.cache_store.stubs(:increment).returns(*1.upto(12).flat_map { |count| [count, count] })

    10.times { patch user_email_change_path, params: { code: "000000" } }
    patch user_email_change_path, params: { code: magic_link.code }

    assert_redirected_to user_email_change_path
    assert_equal I18n.t("users.email_changes.rate_limited"), flash[:alert]
    assert_equal users(:one).email, @user.reload.email
    assert MagicLink.exists?(magic_link.id)
  end

  test "an address taken since the code was sent leaves the code unspent and the account unchanged" do
    magic_link = @user.send_magic_link(for: :email_change, new_email: "contested@example.com")
    verifier = Rails.application.message_verifier(:pending_email_change)
    cookies[:pending_email_change_token] = encrypt_cookie_value(
      :pending_email_change_token,
      verifier.generate(magic_link.new_email, expires_at: magic_link.expires_at)
    )
    other_session = @user.sessions.create!(user_agent: "other", ip_address: "10.0.0.1")
    User.create!(email: "contested@example.com")

    patch user_email_change_path, params: { code: magic_link.code }

    assert_redirected_to edit_user_path
    assert_equal I18n.t("users.email_changes.email_taken"), flash[:alert]
    assert_equal users(:one).email, @user.reload.email
    assert MagicLink.exists?(magic_link.id)
    assert Session.exists?(other_session.id)
  end

  test "a member of an enforced SSO domain cannot move their address out of it" do
    create_sso_connection(organizations(:one), domains: [@user.email.split("@").last], enabled: true, enforced: true,
                                               idp_entity_id: "https://idp.example/entity", idp_sso_url: "https://idp.example/sso",
                                               idp_cert: SamlTestCertificate.pem)
    @user.sessions.destroy_all
    sign_in @user
    @user.sessions.last.update!(authentication: { "method" => "sso" })
    authenticate_sudo(@user)

    assert_no_difference "MagicLink.for_email_change.count" do
      post user_email_change_path, params: { email: "escape@elsewhere.example" }
    end

    assert_equal I18n.t("users.email_changes.sso_domain_required"), flash[:alert]
  end

  test "nobody can move into another organization's enforced SSO domain without belonging to it" do
    create_sso_connection(organizations(:two), domains: ["acme.example"], enabled: true, enforced: true,
                                               idp_entity_id: "https://idp.example/entity", idp_sso_url: "https://idp.example/sso",
                                               idp_cert: SamlTestCertificate.pem)
    authenticate_sudo(@user)

    assert_no_difference "MagicLink.for_email_change.count" do
      post user_email_change_path, params: { email: "me@acme.example" }
    end

    assert_equal I18n.t("users.email_changes.sso_domain_of_other_organization"), flash[:alert]
  end
end
