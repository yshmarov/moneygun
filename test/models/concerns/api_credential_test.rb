# frozen_string_literal: true

require "test_helper"

class ApiCredentialTest < ActiveSupport::TestCase
  test "both credential types exclude secrets and digests from serialization" do
    [users(:one), organizations(:one)].each do |owner|
      token = owner.access_tokens.create!(name: "Integration", scopes: %w[projects:read])
      raw = token.token
      digest = token.token_digest

      [token.serializable_hash, token.as_json(methods: %i[token token_digest])].each do |serialized|
        assert_equal token.name, serialized["name"]
        assert_not serialized.key?("token")
        assert_not serialized.key?("token_digest")
        assert_not_includes serialized.to_json, raw
        assert_not_includes serialized.to_json, digest
      end
    end
  end

  test "reloading either credential type clears its creation-time secret" do
    [users(:one), organizations(:one)].each do |owner|
      token = owner.access_tokens.create!(name: "Integration", scopes: %w[projects:read])
      raw = token.token

      token.reload

      assert_nil token.token
      assert_equal token, token.class.authenticate(raw)
    end
  end

  test "credential status expires at the boundary and revocation takes precedence" do
    [users(:one), organizations(:one)].each do |owner|
      token = owner.access_tokens.create!(name: "Integration", scopes: %w[projects:read])

      assert_equal :active, token.status
      travel_to token.expires_at, with_usec: true do
        assert_equal :expired, token.status
        token.revoke!

        assert_equal :revoked, token.status
      end
    end
  end

  test "every credential acts as the api audit actor" do
    assert_equal "api", users(:one).access_tokens.create!(name: "A", scopes: %w[projects:read]).actor_kind
    assert_includes AuditLog::ACTOR_KINDS, "api"
  end
end
