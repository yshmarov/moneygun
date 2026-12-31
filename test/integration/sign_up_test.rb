# frozen_string_literal: true

require "test_helper"

class SignUpTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  NEWCOMER = "newcomer@example.com"

  test "a campaign link is saved with the account it creates, and a later one changes nothing" do
    get new_session_path, params: { utm_source: "newsletter", utm_campaign: "launch", unknown: "ignored" }

    assert_select "input[type=hidden][name=utm_source][value=newsletter]"
    assert_select "input[type=hidden][name=utm_campaign][value=launch]"
    assert_select "form[action=?] input[name=unknown]", session_path, count: 0
    ask_for_code utm_source: "newsletter", utm_campaign: "launch"
    ask_for_code utm_source: "different"
    enter_code

    assert_predicate newcomer, :email_verified?
    assert_equal({ "utm_source" => "newsletter", "utm_campaign" => "launch" }, newcomer.campaign_attribution)
  end

  test "someone who already had an account gets no campaign" do
    post session_path, params: { browser_check: "1", email_address: users(:one).email, utm_source: "newsletter" }

    assert_empty users(:one).reload.campaign_attribution
  end

  test "malformed campaign data never blocks registration" do
    ask_for_code utm_source: ["newsletter"], utm_campaign: { bad: "value" }

    assert_redirected_to session_magic_link_path
    assert_empty newcomer.campaign_attribution
  end

  test "the application's root and a stale form both keep the campaign" do
    get root_path, params: { utm_source: "newsletter", utm_campaign: "launch", unknown: "ignored" }

    assert_redirected_to new_session_path(utm_source: "newsletter", utm_campaign: "launch")
    ActionController::Base.allow_forgery_protection = true
    ask_for_code utm_source: "newsletter"

    assert_redirected_to new_session_path(utm_source: "newsletter")
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "someone who signed up on their own is welcomed once, after confirming the address, in their language" do
    ask_for_code locale: "fr"
    perform_enqueued_jobs

    assert_empty deliveries("user_mailer.welcome.subject")
    enter_code locale: "fr"
    perform_enqueued_jobs
    delete session_path
    ask_for_code
    perform_enqueued_jobs
    enter_code
    perform_enqueued_jobs
    welcomes = deliveries("user_mailer.welcome.subject")

    assert_equal 1, welcomes.size
    assert_equal I18n.t("user_mailer.welcome.subject", locale: :fr), welcomes.sole.subject
    assert_equal [NEWCOMER], welcomes.sole.to
    assert_includes welcomes.sole.text_part.body.decoded, NEWCOMER
  end

  test "someone an organization invited or added is not welcomed" do
    organizations(:one).invitations.create!(email: NEWCOMER, invited_by: users(:one))
    ask_for_code
    perform_enqueued_jobs
    enter_code
    delete session_path

    added = User.create!(email: "added@example.com")
    organizations(:one).memberships.create!(user: added)
    post session_path, params: { browser_check: "1", email_address: added.email }
    perform_enqueued_jobs
    post session_magic_link_path, params: { code: added.magic_links.sole.code }
    perform_enqueued_jobs

    assert_predicate newcomer, :email_verified?
    assert_predicate added.reload, :email_verified?
    assert_empty deliveries("user_mailer.welcome.subject")
  end

  private

  def newcomer = User.find_by!(email: NEWCOMER)

  def ask_for_code(**) = post(session_path, params: { browser_check: "1", email_address: NEWCOMER, ** })

  def enter_code(**) = post(session_magic_link_path, params: { code: newcomer.magic_links.sole.code, ** })

  def deliveries(subject_key)
    subjects = %i[en fr].map { I18n.t(subject_key, locale: it) }
    ActionMailer::Base.deliveries.select { subjects.include?(it.subject) }
  end
end
