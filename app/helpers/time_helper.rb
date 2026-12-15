# frozen_string_literal: true

module TimeHelper
  PATTERNS = {
    en: { long: "%b %d, %Y, %l:%M %p", short_time: "%b %d, %l:%M %p", short: "%b %d, %Y" },
    # Day first and 24-hour, as browsers format these locales; %p upper-cases words like "nachmittags".
    other: { long: "%-d %b %Y, %H:%M", short_time: "%-d %b, %H:%M", short: "%-d %b %Y" }
  }.freeze

  # Renders a <time> tag with server-side fallback, upgraded to local time via Stimulus.
  # Replaces the `local_time` gem helper.
  #
  # Formats:
  #   :short      — "Feb 17, 2026"
  #   :short_time — "Feb 17, 10:00 AM"
  #   :long       — "Feb 17, 2026, 10:00 AM"
  def local_time_tag(datetime, format: :short)
    return if datetime.nil?

    patterns = PATTERNS.fetch(I18n.locale == :en ? :en : :other)

    tag.time(
      I18n.l(datetime.utc, format: patterns.fetch(format, patterns[:short])).strip,
      datetime: datetime.utc.iso8601,
      data: {
        controller: "local-time",
        local_time_format_value: format.to_s
      }
    )
  end
end
