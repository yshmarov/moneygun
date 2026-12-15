# frozen_string_literal: true

require "test_helper"

class RecipientLanguageTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  test "a sign-in code is written in the language the reader asked in" do
    user = users(:one)

    I18n.with_locale(:fr) { user.send_magic_link }
    perform_enqueued_jobs

    assert_includes ActionMailer::Base.deliveries.last.subject, "est votre code de vérification"
  end

  test "the language a reader chose beats the language of the request" do
    user = users(:one)
    user.update!(locale: "en")

    I18n.with_locale(:fr) { user.send_magic_link }
    perform_enqueued_jobs

    assert_includes ActionMailer::Base.deliveries.last.subject, "is your Moneygun verification code"
  end

  test "an email triggered by someone else uses the recipient's saved language" do
    new_owner = users(:two)
    new_owner.update!(locale: "fr")
    organization = organizations(:one)

    I18n.with_locale(:en) { OrganizationMailer.with(recipient: new_owner).ownership_transferred(new_owner, organization).deliver_later }
    perform_enqueued_jobs

    assert_equal I18n.t("organization_mailer.ownership_transferred.subject", organization_name: organization.name, locale: :fr),
                 ActionMailer::Base.deliveries.last.subject
  end

  test "an invitation to an account is written in that account's language" do
    invitation = invitations(:pending)
    users(:unassociated).update!(locale: "fr")

    I18n.with_locale(:en) { invitation.deliver }
    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

    assert_equal "Invitation à rejoindre #{invitation.organization.name}", ActionMailer::Base.deliveries.last.subject
  end

  test "an invitation to someone without an account follows the language it was asked in, else the default" do
    invitation = invitations(:pending)
    invitation.update!(email: "stranger@example.com")

    assert_equal I18n.default_locale, invitation.mail_locale
    assert_equal :fr, invitation.mail_locale(requested_in: :fr)
  end

  test "unknown languages fall back to the default" do
    assert_equal I18n.default_locale, MailLocale.resolve(saved: "xx", requested_in: "yy")
  end

  test "mail with no named reader keeps the language it was sent in" do
    user = users(:two)

    I18n.with_locale(:fr) { UserMailer.two_factor_disabled(user).deliver_later }
    perform_enqueued_jobs

    assert_equal I18n.t("user_mailer.two_factor_disabled.subject", locale: :fr), ActionMailer::Base.deliveries.last.subject
  end
end
