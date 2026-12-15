# frozen_string_literal: true

require "test_helper"

class OperatorAlertTest < ActiveSupport::TestCase
  test "alerts go to the operator address, or to the site's own while that is blank" do
    assert_equal Rails.application.config_for(:settings).dig(:site, :email), OperatorAlert.recipient

    Rails.application.stubs(:config_for).with(:settings).returns({ site: { email: "hello@example.org", operator_email: "ops@example.org" } })

    assert_equal "ops@example.org", OperatorAlert.recipient
  end
end
