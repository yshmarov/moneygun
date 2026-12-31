# frozen_string_literal: true

module TimeHelper
  # Renders a <time> tag with server-side fallback, upgraded to local time via Stimulus.
  # Replaces the `local_time` gem helper.
  #
  # Formats:
  #   :short      — "Feb 17, 2026"
  #   :short_time — "Feb 17, 10:00 AM"
  #   :long       — "Feb 17, 2026, 10:00 AM"
  #   :weekday    — "Tuesday, February 17, 10:00 AM"
  PATTERNS = {
    en: { long: "%b %d, %Y, %l:%M %p", short_time: "%b %d, %l:%M %p", short: "%b %d, %Y", weekday: "%A, %B %-d, %l:%M %p" },
    # Day first and 24-hour, as browsers format these locales; %p upper-cases words like "nachmittags".
    other: { long: "%-d %b %Y, %H:%M", short_time: "%-d %b, %H:%M", short: "%-d %b %Y", weekday: "%A %-d %B, %H:%M" },
    # Japanese writes year, month and day with counters; the abbreviated month alone would read "18 12月 2026".
    ja: { long: "%Y年%-m月%-d日 %-H:%M", short_time: "%-m月%-d日 %-H:%M", short: "%Y年%-m月%-d日", weekday: "%-m月%-d日%A %-H:%M" }
  }.freeze

  def local_time_tag(datetime, format: :short)
    return if datetime.nil?

    patterns = PATTERNS.fetch(I18n.locale) { PATTERNS[:other] }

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
