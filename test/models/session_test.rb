# frozen_string_literal: true

require "test_helper"

class SessionTest < ActiveSupport::TestCase
  test "stores only a digest of the cookie token, which cannot itself be replayed" do
    token = users(:one).sessions.create!.token
    stored = Session.sole

    assert_nil stored.token
    assert_equal Session.digest(token), stored.token_digest
    assert_nil Session.resume_from_cookie(stored.token_digest)
    assert_equal stored, Session.resume_from_cookie(token)
  end

  test "resumes a live token session and touches activity" do
    session = users(:one).sessions.create!(last_seen_at: 1.hour.ago)
    previous_seen_at = session.last_seen_at

    resumed = Session.resume_from_cookie(session.token)

    assert_equal session, resumed
    assert_operator resumed.reload.last_seen_at, :>, previous_seen_at
  end

  test "an emailed-code session ends once its address falls under enforced SSO, and an SSO session does not" do
    emailed = users(:one).sessions.create!(authentication: { "method" => "magic_link" })
    sso = users(:one).sessions.create!(authentication: { "method" => "sso" })
    domain = users(:one).email.split("@").last
    create_sso_connection(organizations(:one), domains: [domain], enabled: true, enforced: true,
                                               idp_entity_id: "https://idp.example/entity", idp_sso_url: "https://idp.example/sso",
                                               idp_cert: SamlTestCertificate.pem)

    assert_nil Session.resume_from_cookie(emailed.token)
    assert_not Session.exists?(emailed.id)
    assert_equal sso, Session.resume_from_cookie(sso.token)
  end

  test "destroys a session after the idle timeout" do
    session = users(:one).sessions.create!(last_seen_at: (Session::IDLE_TIMEOUT + 1.day).ago)

    assert_nil Session.resume_from_cookie(session.token)
    assert_not Session.exists?(session.id)
  end

  test "does not resume the session of an account banned or redacted since" do
    session = users(:one).sessions.create!
    users(:one).update!(banned_at: Time.current)

    assert_nil Session.resume_from_cookie(session.token)
    assert_not Session.exists?(session.id)
  end

  test "ends a session at the maximum lifetime however recently it was used" do
    session = users(:one).sessions.create!(last_seen_at: 1.hour.ago)
    session.update_column(:created_at, (Session::MAX_LIFETIME + 1.day).ago) # rubocop:disable Rails/SkipsModelValidations

    assert_includes Session.expired, session
    assert_nil Session.resume_from_cookie(session.token)
    assert_not Session.exists?(session.id)
  end

  test "the cookie never outlives the maximum lifetime" do
    session = users(:one).sessions.create!

    assert_in_delta Session::IDLE_TIMEOUT.from_now.to_f, session.cookie_expires_at.to_f, 1

    travel Session::MAX_LIFETIME - 1.day do
      assert_in_delta (session.created_at + Session::MAX_LIFETIME).to_f, session.cookie_expires_at.to_f, 1
    end
  end

  test "does not resume a session from a recycled database id" do
    session = users(:one).sessions.create!

    assert_nil Session.resume_from_cookie(session.id.to_s)
    assert_nil Session.resume_from_cookie(session.signed_id)
  end
end
