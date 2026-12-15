# frozen_string_literal: true

require "test_helper"

class FilterRedirectTest < ActiveSupport::TestCase
  test "the logged redirect target hides invitation tokens and storage links" do
    assert_equal "[FILTERED]", filtered_location("https://example.com/me/invitations/secret-invitation-token")
    assert_equal "[FILTERED]", filtered_location("https://example.com/rails/active_storage/blobs/redirect/signed/file.pdf")
  end

  test "ordinary redirects stay readable" do
    assert_equal "https://example.com/organizations", filtered_location("https://example.com/organizations")
  end

  private

  def filtered_location(url)
    env = Rack::MockRequest.env_for("/", "action_dispatch.redirect_filter" => Rails.application.config.filter_redirect)
    response = ActionDispatch::Response.new
    response.request = ActionDispatch::Request.new(env)
    response.location = url
    response.filtered_location
  end
end
