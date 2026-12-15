# frozen_string_literal: true

require "test_helper"

class WebhookEndpointTest < ActiveSupport::TestCase
  # The address is stored encrypted, and the stored text is longer than the address.
  # Random characters, because encryption compresses a repetitive address.
  test "the longest allowed address can be saved" do
    prefix = "https://receiver.example/"
    url = prefix + SecureRandom.alphanumeric(2000 - prefix.length)
    endpoint = organizations(:one).webhook_endpoints.create!(name: "Long", url:, events: WebhookEndpoint::EVENTS)

    assert_equal url, endpoint.reload.url
    assert_operator endpoint.ciphertext_for(:url).length, :>, 2000
    endpoint.url = "#{url}a"

    assert_not endpoint.valid?
    assert endpoint.errors.of_kind?(:url, :too_long)
  end
end
