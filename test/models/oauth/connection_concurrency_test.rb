# frozen_string_literal: true

require "test_helper"

class Oauth::ConnectionConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @user = users(:one)
    @organization = Organization.create!(name: "Assistant policy", owner: @user)
    @application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)
  end

  teardown do
    @application.destroy!
    @organization.reload.destroy!
  end

  test "an approval using the old policy cannot survive disabling assistants" do
    selected = Organization.find(@organization.id)
    approval = nil

    Organization.transaction do
      @organization.forbid_assistants!
      approval = Thread.new do
        Oauth::Connection.with_connection do |connection|
          connection.transaction do
            connection.execute("SET LOCAL lock_timeout = '250ms'")
            authorize(selected)
          end
        end
      rescue ActiveRecord::LockWaitTimeout => e
        e
      end

      # The disable stays open until PostgreSQL confirms the approval cannot pass it.
      assert approval.join(10), "OAuth approval did not finish"
      assert_kind_of ActiveRecord::LockWaitTimeout, approval.value
    end

    assert_raises(ActiveRecord::RecordInvalid) { authorize(selected) }
    @organization.update!(assistants_allowed: true)

    assert_not @application.connections.active.reaching(@organization).exists?
  ensure
    approval&.join(10)
  end

  private

  def authorize(organization)
    Oauth::Connection.authorize!(user: @user, application: @application, scopes: %w[projects:read], organizations: [organization])
  end
end
