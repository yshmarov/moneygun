# frozen_string_literal: true

require "test_helper"

class ReservedDomainInterceptorTest < ActiveSupport::TestCase
  test "drops reserved recipients and delivers to the rest" do
    message = Mail.new(to: [ "ada@example.com", "owner@acme.io" ], cc: "x@demo.test", bcc: "y@mail.example.org")

    ReservedDomainInterceptor.delivering_email(message)

    assert_equal [ "owner@acme.io" ], message.destinations
    assert message.perform_deliveries
  end

  test "cancels a message with only reserved recipients" do
    message = Mail.new(to: "ada@example.com", bcc: "z@nowhere.invalid")

    ReservedDomainInterceptor.delivering_email(message)

    assert_not message.perform_deliveries
  end

  test "keeps look-alike real domains" do
    message = Mail.new(to: [ "a@example.co.uk", "b@myexample.com", "c@latest.dev" ])

    ReservedDomainInterceptor.delivering_email(message)

    assert_equal 3, message.destinations.size
    assert message.perform_deliveries
  end
end
