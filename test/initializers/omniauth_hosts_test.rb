# frozen_string_literal: true

require "test_helper"

class OmniauthHostsTest < ActiveSupport::TestCase
  test "OmniAuth repeats the host authorization list when one is configured" do
    hosts = Rails.application.config.hosts.presence

    if hosts
      assert_equal hosts, OmniAuth.config.allowed_hosts
    else
      assert_nil OmniAuth.config.allowed_hosts
    end
  end
end
