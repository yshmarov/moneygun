# frozen_string_literal: true

require "test_helper"

class Oauth::ConnectionTest < ActiveSupport::TestCase
  READ = %w[projects:read members:read].freeze

  setup do
    @user = users(:one)
    @organization = organizations(:one)
    @application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
  end

  test "reaches only the ticked organizations, with the person's own membership" do
    connection = authorize

    assert connection.permits?(memberships(:one))
    assert_not connection.permits?(memberships(:two))
    assert_not authorize.permits?(Membership.new(user: users(:two), organization: @organization))
  end

  test "refuses organizations the person does not belong to, or that are blocked" do
    assert_raises(ActiveRecord::RecordInvalid) { authorize(organizations: [organizations(:two)]) }
    assert_raises(ActiveRecord::RecordInvalid) { authorize(organizations: []) }
    Flipper.enable(:integrations_blocked, organizations(:one))

    assert_raises(ActiveRecord::RecordInvalid) { authorize }
  end

  test "scopes must be known, and accepting invitations cannot be delegated" do
    assert_raises(ActiveRecord::RecordInvalid) { authorize(scopes: %w[reports:write]) }
    assert_raises(ActiveRecord::RecordInvalid) { authorize(scopes: %w[invitations:respond]) }
  end

  test "ends 90 days after consent, on revocation, and when its owner is banned" do
    connection = authorize

    travel_to(91.days.from_now) { assert_equal "expired", connection.refusal_code }
    @user.ban!

    assert_equal "unavailable", connection.reload.refusal_code
    connection.revoke!

    assert_equal "revoked", connection.refusal_code
  end

  test "consents by one person take turns, and the trail records where the app sends people" do
    statements = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { statements << payload[:sql] }, "sql.active_record") { authorize }

    assert_operator(statements.index { it.match?(/FROM "users".*FOR UPDATE/) }, :<, statements.index { it.include?('INSERT INTO "oauth_connections"') })
    assert_equal "assistant.example", @organization.audit_logs.where(action: "integration.connection_created").sole.metadata["client_address"]
  end

  test "a new consent for the same app replaces the earlier connection" do
    earlier = authorize
    later = authorize(scopes: READ + %w[audit_log:read])

    assert_predicate earlier.reload, :revoked_at?
    assert_predicate later, :usable?
  end

  test "revoking ends every token and records it in each organization's trail" do
    connection = authorize
    token = connection.access_tokens.create!(application: @application, resource_owner_id: @user.id, expires_in: 3600)
    connection.revoke!

    assert_predicate token.reload, :revoked?
    assert_equal %w[integration.connection_created integration.connection_revoked],
                 @organization.audit_logs.where("action LIKE 'integration.connection%'").order(:id).pluck(:action)
  end

  test "an organization can leave a connection, and the last one out ends it" do
    membership = @user.memberships.create!(organization: organizations(:two), role: "admin")
    connection = authorize(organizations: [@organization, membership.organization])
    connection.revoke_for!(@organization)

    assert_not connection.permits?(memberships(:one))
    assert connection.permits?(membership)
    connection.revoke_for!(membership.organization)

    assert_predicate connection.reload, :revoked_at?
  end

  private

  def authorize(scopes: READ, organizations: [@organization])
    Oauth::Connection.authorize!(user: @user, application: @application, scopes:, organizations:)
  end
end
