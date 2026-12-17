# frozen_string_literal: true

require "test_helper"

class OperatorAlertTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test "alerts go to the operator address, or to the site's own while that is blank" do
    assert_equal Rails.application.config_for(:settings).dig(:site, :email), OperatorAlert.recipient

    Rails.application.stubs(:config_for).with(:settings).returns({ site: { email: "hello@example.org", operator_email: "ops@example.org" } })

    assert_equal "ops@example.org", OperatorAlert.recipient
  end

  test "a platform admin signing in alerts the operator with the device and a way to end the session" do
    admin = users(:one)
    admin.update!(admin: true)
    Session.any_instance.stubs(browser_name: "Firefox", platform_name: "macOS")

    assert_enqueued_emails 1 do
      admin.sessions.create!(ip_address: "203.0.113.7")
    end
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last

    assert_equal [OperatorAlert.recipient], mail.to
    assert_equal "[Moneygun] A platform admin signed in", mail.subject
    assert_includes mail.body.to_s, "#{admin.email} signed in with Firefox on macOS."
    assert_includes mail.body.to_s, "http://example.com/me/sessions"
    assert_includes mail.body.to_s, "http://example.com/admin/avo/resources/users/#{admin.id}"
    assert_not_includes mail.body.to_s, "203.0.113.7"
  end

  test "anyone else signing in alerts nobody" do
    users(:two).update!(admin: false)

    assert_no_enqueued_emails { users(:two).sessions.create! }
  end

  test "granting platform admin access alerts the operator, with who granted it, and revoking it does not" do
    user = users(:two)
    user.update!(admin: false)
    granter = users(:one)

    assert_enqueued_emails 1 do
      Current.set(user: granter) { user.update!(admin: true) }
    end
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last

    assert_equal "[Moneygun] A user got platform admin access", mail.subject
    assert_includes mail.body.to_s, "#{user.email} got platform admin access, granted by #{granter.email}."

    assert_no_enqueued_emails { user.update!(admin: false) }
  end

  test "access granted from a console is attributed to a console or script" do
    user = users(:two)
    user.update!(admin: false)

    assert_enqueued_emails(1) { user.update!(admin: true) }
    perform_enqueued_jobs

    assert_includes ActionMailer::Base.deliveries.last.body.to_s, "granted by a console or script."
  end
end
