# frozen_string_literal: true

require "test_helper"

class User::AccessTokenTest < ActiveSupport::TestCase
  READ = %w[projects:read members:read].freeze

  setup { @user = users(:one) }
  teardown { Current.reset }

  test "stores a digest and supports independent expiry and revocation" do
    token = @user.access_tokens.create!(name: "Integration", scopes: READ)
    raw = token.token

    assert_match(/\Amg_pat_/, raw)
    assert_equal token, User::AccessToken.authenticate(raw)
    assert_nil User::AccessToken.find(token.id).token
    assert_equal Digest::SHA256.hexdigest(raw), token.token_digest
    travel_to 91.days.from_now do
      assert_nil User::AccessToken.authenticate(raw)
    end
    token.revoke!

    assert_nil User::AccessToken.authenticate(raw)
  end

  test "a personal token follows its owner into every active membership and no other" do
    token = @user.access_tokens.create!(name: "Integration", scopes: READ)

    assert token.permits?(memberships(:one))
    assert_not token.permits?(memberships(:two))
  end

  test "scopes must be known, present and are fixed at issuance" do
    assert_not @user.access_tokens.new(name: "None", scopes: []).valid?
    assert_not @user.access_tokens.new(name: "Unknown", scopes: %w[projects:delete]).valid?
    token = @user.access_tokens.create!(name: "Read", scopes: READ + [""])

    assert_equal READ, token.scopes
    assert_raises(ActiveRecord::ReadonlyAttributeError) { token.update!(scopes: User::AccessToken::SCOPES) }
  end

  test "an organization token cannot be presented as a personal one" do
    organization_token = organizations(:one).access_tokens.create!(name: "Automation", scopes: READ)

    assert_nil User::AccessToken.identify(organization_token.token)
  end

  test "banned and redacted owners cannot authenticate" do
    token = @user.access_tokens.create!(name: "Integration", scopes: READ)
    @user.ban!

    assert_nil User::AccessToken.authenticate(token.token)
    assert_equal "unavailable", token.reload.refusal_code
  end

  test "an owner whose sign-in is enforced through single sign-on cannot use a personal token" do
    token = @user.access_tokens.create!(name: "Integration", scopes: READ)
    create_sso_connection(organizations(:one), domains: ["superails.com"], enabled: true, enforced: false, idp_entity_id: "https://idp.example.com/entity",
                                               idp_sso_url: "https://idp.example.com/sso", idp_cert: SamlTestCertificate.pem)

    assert_predicate token.reload, :usable?
    SsoConnection.find_by!(organization: organizations(:one)).update_columns(enforced: true) # rubocop:disable Rails/SkipsModelValidations

    assert_equal "unavailable", token.reload.refusal_code
    assert_not Integrations.available_to?(@user)
  end

  test "deleting or redacting the account deletes its personal tokens" do
    user = User.create!(email: "token-owner@example.test")
    user.access_tokens.create!(name: "A", scopes: READ)

    assert_difference "User::AccessToken.count", -1 do
      user.erase!
    end
    other = User.create!(email: "token-owner2@example.test")
    other.access_tokens.create!(name: "A", scopes: READ)
    organizations(:one).memberships.create!(user: other, role: "member")
    AuditLog.log!(organization: organizations(:one), actor: other.memberships.first, action: "project.viewed", actor_kind: "member")

    assert_difference "User::AccessToken.count", -1 do
      other.erase!
    end
  end

  test "the active limit frees capacity on revocation and expiry" do
    tokens = Array.new(User::AccessToken::ACTIVE_LIMIT) { @user.access_tokens.create!(name: "Key #{it}", scopes: READ) }
    rejected = @user.access_tokens.new(name: "Overflow", scopes: READ)

    assert_not rejected.save
    assert_includes rejected.errors[:base], I18n.t("integrations.tokens.limit", limit: User::AccessToken::ACTIVE_LIMIT)
    tokens.first.revoke!

    assert rejected.save
    travel_to 91.days.from_now do
      assert @user.access_tokens.create!(name: "After expiry", scopes: READ)
    end
  end

  test "creation and revocation are audited with the token type and never its secret" do
    Current.user = @user
    token = @user.access_tokens.create!(name: "Audited", scopes: READ)
    token.revoke!
    logs = AuditLog.where(action: %w[integration.token_created integration.token_revoked], actor: @user)

    assert_equal 2, logs.count
    assert_equal %w[personal], logs.map { it.metadata["token_type"] }.uniq
    assert_not_includes logs.to_json, token.token_digest
  end

  test "activity writes are conditional per kind and never move timestamps backwards" do
    token = @user.access_tokens.create!(name: "Metrics", scopes: READ)
    stale = User::AccessToken.find(token.id)
    travel_to Time.current.change(usec: 0)
    begin
      token.record_activity(:used)
      token.record_activity(:successful)
      token.record_activity(:refused, code: "not_found")
      recorded = token.reload.last_used_at
      travel 30.seconds
      stale.record_activity(:used)
      stale.record_activity(:refused, code: "forbidden")

      assert_equal recorded, token.reload.last_used_at
      assert_equal "not_found", token.last_refusal_code
      travel 31.seconds
      stale.record_activity(:used)

      assert_operator token.reload.last_used_at, :>, recorded
    ensure
      travel_back
    end
    assert_raises(ArgumentError) { token.record_activity(:refused, code: "private request details") }
  end

  test "activity storage failure does not change authorization" do
    token = @user.access_tokens.create!(name: "Metrics", scopes: READ)
    ActiveRecord::Relation.any_instance.stubs(:update_all).raises(ActiveRecord::StatementInvalid, "secret diagnostic")
    Rails.logger.expects(:warn).with("Integration token activity could not be recorded")
    token.record_activity(:used)

    assert_predicate token, :usable?
  end
end
