# frozen_string_literal: true

# A Trusted Types violation reduced to what the sink inventory needs: which
# sink, and which script line wrote to it.
#
# Browsers attach a sample to every such report, the sink name followed by the
# first 40 characters written to it. On an authenticated page those characters
# can be what a person typed, and no CSP keyword turns the sample off, so only
# the sink name before the "|" survives.
class TrustedTypesViolation
  DIRECTIVE = "require-trusted-types-for"
  MAX_POSITION = 10_000_000

  def self.from(report)
    new(report) if report.is_a?(Hash) && report["effective-directive"] == DIRECTIVE
  end

  def initialize(report)
    @report = report
  end

  def to_s
    "[CSP] trusted types: sink=#{sink.presence || 'unknown'} source=#{source}"
  end

  private

  def sink
    @report["script-sample"].to_s.split("|", 2).first.to_s.gsub(/[^\w ]/, "").first(64)
  end

  # The script's path only: a query string or the page URL could carry a token
  # or a private identifier.
  def source
    path = URI.parse(@report["source-file"].to_s).path.to_s.gsub(%r{[^\w/.-]}, "").first(256)
    [path.presence || "inline", position("line-number"), position("column-number")].join(":")
  rescue URI::InvalidURIError
    "unknown"
  end

  def position(key)
    value = @report[key]
    value.is_a?(Integer) && value.between?(0, MAX_POSITION) ? value : 0
  end
end
