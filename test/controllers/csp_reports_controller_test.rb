# frozen_string_literal: true

require "test_helper"

class CspReportsControllerTest < ActionDispatch::IntegrationTest
  test "accepts reports without authentication" do
    post csp_reports_url,
         params: { "csp-report" => { "blocked-uri" => "https://evil.example/x.js" } }.to_json,
         headers: { "CONTENT_TYPE" => "application/csp-report" }

    assert_response :no_content
  end

  test "tolerates malformed reports" do
    post csp_reports_url, params: "not json", headers: { "CONTENT_TYPE" => "application/csp-report" }

    assert_response :no_content
  end

  test "accepts a JSON body that is not an object" do
    post csp_reports_url, params: "[1]", headers: { "CONTENT_TYPE" => "application/csp-report" }

    assert_response :no_content
  end

  test "does not log document URLs" do
    output = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(output)

    post csp_reports_url,
         params: { "csp-report" => { "document-uri" => "https://example.com/private/secret", "blocked-uri" => "https://evil.example/x.js" } }.to_json,
         headers: { "CONTENT_TYPE" => "application/csp-report" }

    assert_no_match "private/secret", output.string
    assert_match "evil.example", output.string
  ensure
    Rails.logger = original_logger
  end

  test "logs a Trusted Types violation by sink and script line, never the sampled text or page" do
    report = {
      "csp-report" => {
        "document-uri" => "https://example.com/private/SECRETCODE",
        "effective-directive" => "require-trusted-types-for",
        "blocked-uri" => "trusted-types-sink",
        "script-sample" => "Element innerHTML|<p>typed private text",
        "source-file" => "https://example.com/assets/turbo.min-abc123.js?SECRETCODE",
        "line-number" => 12,
        "column-number" => 345
      }
    }
    log = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    post csp_reports_url, params: report.to_json, headers: { "CONTENT_TYPE" => "application/csp-report" }

    assert_response :no_content
    assert_match "[CSP] trusted types: sink=Element innerHTML source=/assets/turbo.min-abc123.js:12:345", log.string
    assert_no_match(/SECRETCODE|private text/, log.string)
  ensure
    Rails.logger = original_logger
  end
end
