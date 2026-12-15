# frozen_string_literal: true

require "test_helper"

class TrustedTypesReportOnlyTest < ActiveSupport::TestCase
  test "adds the report-only policy to a sampled HTML response" do
    headers = call_with(content_type: "text/html; charset=utf-8", sample_rate: 1)

    assert_equal TrustedTypesReportOnly::POLICY, headers["content-security-policy-report-only"]
  end

  test "leaves responses that run no script alone" do
    headers = call_with(content_type: "application/json", sample_rate: 1)

    assert_nil headers["content-security-policy-report-only"]
  end

  test "leaves page loads outside the sample alone" do
    headers = call_with(content_type: "text/html", sample_rate: 0)

    assert_nil headers["content-security-policy-report-only"]
  end

  test "refuses a sample rate outside 0 to 1" do
    assert_raises(ArgumentError) { TrustedTypesReportOnly.new(nil, sample_rate: 2) }
  end

  private

  def call_with(content_type:, sample_rate:)
    app = ->(_env) { [200, { "content-type" => content_type }, []] }
    TrustedTypesReportOnly.new(app, sample_rate:).call({})[1]
  end
end
