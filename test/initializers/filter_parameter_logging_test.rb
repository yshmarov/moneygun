# frozen_string_literal: true

require "test_helper"

class FilterParameterLoggingTest < ActiveSupport::TestCase
  test "filters one-time codes and SAML assertions" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    filtered = filter.filter("code" => "123456", "SAMLResponse" => "assertion", "country_code" => "PL")

    assert_equal({ "code" => "[FILTERED]", "SAMLResponse" => "[FILTERED]", "country_code" => "PL" }, filtered)
  end

  test "keeps webhook URLs out of logs from both the form and the API" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    url = "https://receiver.example/key"

    filtered = filter.filter("webhook_endpoint" => { "url" => url }, "webhook" => { "url" => url }, "project" => { "url" => "kept" })

    assert_equal({ "webhook_endpoint" => { "url" => "[FILTERED]" }, "webhook" => { "url" => "[FILTERED]" }, "project" => { "url" => "kept" } }, filtered)
  end
end
