# frozen_string_literal: true

require "test_helper"

class Organization::AccessTokenTest < ActiveSupport::TestCase
  READ = %w[projects:read members:read].freeze

  setup do
    @organization = organizations(:one)
    Current.membership = memberships(:one)
  end
  teardown { Current.reset }

  test "belongs to the organization and survives its creator leaving" do
    Current.membership = @organization.memberships.create!(user: users(:unassociated), role: "admin")
    token = @organization.access_tokens.create!(name: "Slack", scopes: READ)
    Current.membership.update!(deactivated_at: Time.current)

    assert_match(/\Amg_oat_/, token.token)
    assert_equal token, Organization::AccessToken.authenticate(token.token)
    assert token.permits?(@organization)
    assert_not token.permits?(organizations(:two))
  end

  test "cannot hold personal-only scopes and stops working when the organization is deleted" do
    %w[organizations:create invitations:respond projects:write].each do |scope|
      assert_not Organization::AccessToken.new(organization: @organization, name: "Setup", scopes: [scope]).valid?, scope
    end
    token = @organization.access_tokens.create!(name: "Slack", scopes: READ)
    @organization.update!(deleted_at: Time.current)

    assert_equal "unavailable", token.reload.refusal_code
  end

  test "creation and revocation are audited in the organization with the token type" do
    token = @organization.access_tokens.create!(name: "Slack", scopes: READ)
    token.revoke!

    logs = @organization.audit_logs.where(action: %w[integration.token_created integration.token_revoked])

    assert_equal(%w[organization organization], logs.map { it.metadata["token_type"] })
  end

  test "an organization with tokens can be destroyed" do
    organization = Organization.create!(name: "Doomed", owner: users(:three))
    organization.access_tokens.create!(name: "Slack", scopes: READ)

    assert_difference "Organization::AccessToken.count", -1 do
      organization.destroy!
    end
  end
end
