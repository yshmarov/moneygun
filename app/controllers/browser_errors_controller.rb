# frozen_string_literal: true

# Receives JavaScript errors from app/javascript/error_reporter.js and records
# them next to the server's own errors.
class BrowserErrorsController < ApplicationController
  MAX_REPORT_SIZE = 16.kilobytes

  allow_unauthenticated_access
  # Reports come without cookies, so there is no session to forge.
  skip_forgery_protection
  rate_limit to: 10, within: 1.hour, by: -> { anonymous_ip }, name: "browser"
  # Each new error can email the operator, and anyone can post one.
  rate_limit to: 60, within: 1.hour, by: -> { "everyone" }, name: "total"

  def create
    return head :content_too_large if request.content_length.to_i > MAX_REPORT_SIZE

    if (error = BrowserError.from(report))
      Rails.error.report(error, handled: false, severity: :error, source: BrowserError::SOURCE, context: { page: error.page }.compact)
    end

    head :no_content
  end

  private

  def report
    JSON.parse(request.raw_post)
  rescue JSON::ParserError
    nil
  end
end
