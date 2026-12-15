# frozen_string_literal: true

# Reports, without blocking, every raw string a page's JavaScript writes into
# an HTML sink (innerHTML, insertAdjacentHTML, DOMParser...). The inventory
# tells us what enforcing Trusted Types would break before we try it.
#
# It is a second, report-only header so the enforced policy stays untouched.
class TrustedTypesReportOnly
  HEADER = "content-security-policy-report-only"
  POLICY = "require-trusted-types-for 'script'; report-uri /csp-reports"

  def initialize(app, sample_rate:)
    raise ArgumentError, "sample rate must be between 0 and 1" unless sample_rate.between?(0, 1)

    @app = app
    @sample_rate = sample_rate
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers[HEADER] ||= POLICY if html?(headers) && sampled?
    [status, headers, body]
  end

  private

  # Only documents run script. A document keeps the policy it loaded with
  # across Turbo Drive visits, so each sampled page load reports until the tab
  # reloads.
  def html?(headers)
    headers[Rack::CONTENT_TYPE].to_s.start_with?("text/html")
  end

  def sampled?
    Random.rand < @sample_rate
  end
end
