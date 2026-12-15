# frozen_string_literal: true

require "test_helper"

class User::AccessTokenConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @user = User.create!(email: "token-quota@example.test")
    Current.user = @user
  end
  teardown do
    AuditLog.where(actor_type: "User", actor_id: @user.id).delete_all
    @user.destroy!
    Current.reset
  end

  test "concurrent issuers cannot exceed the active credential limit" do
    (User::AccessToken::ACTIVE_LIMIT - 1).times { @user.access_tokens.create!(name: "Existing", scopes: %w[projects:read]) }
    ready = Queue.new
    start = Queue.new
    threads = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          owner = User.find(@user.id)
          ready << true
          start.pop
          Current.set(user: owner) { owner.access_tokens.create(name: "Concurrent", scopes: %w[projects:read]).persisted? }
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }

    assert_equal [false, true], threads.map(&:value).sort_by(&:to_s)
    assert_equal User::AccessToken::ACTIVE_LIMIT, @user.access_tokens.active.count
  end
end
