# frozen_string_literal: true

# Tells whoever runs the application that something is wrong with it, by email
# to site.operator_email (config/settings.yml), or to site.email while that is
# blank. Says what happened and where to look, and never quotes customer data.
module OperatorAlert
  # A failure that puts an id in its message is a new error every time. The
  # dashboard still shows them all; the inbox gets this many an hour.
  HOURLY_LIMIT = 20
  SOURCES = {
    "application.action_dispatch" => "It happened in a web request.",
    "application.active_job" => "It happened in a background job.",
    "application.runner.railties" => "It happened in a Rails runner script.",
    BrowserError::SOURCE => "It happened in someone's browser."
  }.freeze

  class << self
    # The exception's message stays out: it can quote customer data.
    def error_opened(error, reopened:)
      return unless within_limit?("errors")

      deliver(subject: reopened ? "#{error.exception_class} happened again" : "New error: #{error.exception_class}",
              lines: ["#{reopened ? 'An error marked as resolved happened again' : 'A new error was recorded'}: #{error.exception_class} (severity: #{error.severity}).", SOURCES[error.source]].compact,
              url: routes.solid_errors_url + "/#{error.id}")
    end

    def monitor_silent(since:)
      deliver(subject: "The uptime monitor stopped checking",
              lines: ["The uptime monitor stopped calling the application. Its last check was at #{format_time(since)}.",
                      "The application may be fine, but nobody would be told if it went down. Look at the monitor's own schedule and at the health dashboard."],
              url: routes.allgood_url)
    end

    def monitor_resumed(silent_since:, resumed_at:)
      minutes = ((resumed_at - silent_since) / 60).round
      deliver(subject: "The uptime monitor is checking again",
              lines: ["The uptime monitor is calling the application again. Its check came at #{format_time(resumed_at)}, after #{minutes} minutes without checks."],
              url: routes.allgood_url)
    end

    # Someone got platform admin access. Never rate limited: it is rare, and it
    # is the alert that matters most when it was not meant to happen.
    def admin_granted(user, by:)
      deliver(subject: "A user got platform admin access",
              lines: ["#{user.email} got platform admin access, granted by #{by&.email || 'a console or script'}.",
                      "If you did not expect this, remove the access in the admin panel and look at the audit log."],
              url: user_url(user))
    end

    # Someone signed in to a platform admin account. A stolen session or sign-in
    # link is the way in, so the email says which device it was and where to end it.
    def admin_signed_in(session)
      device = [session.browser_name, session.platform_name].compact.join(" on ").presence || "an unknown browser"
      deliver(subject: "A platform admin signed in",
              lines: ["#{session.user.email} signed in with #{device}.",
                      "If it was not them, end that session now: #{routes.user_sessions_url}"],
              url: user_url(session.user))
    end

    def recipient
      site = Rails.application.config_for(:settings)[:site]
      site[:operator_email].presence || site[:email]
    end

    private

    def deliver(**)
      OperatorMailer.alert(**).deliver_later
    end

    # Solid Cache counts atomically across processes. A cache that is down
    # returns nil, and then the alert goes out.
    def within_limit?(kind)
      count = Rails.cache.increment("operator-alerts:#{kind}", 1, expires_in: 1.hour)
      count.nil? || count <= HOURLY_LIMIT
    end

    def user_url(user) = "#{routes.avo_url}/resources/users/#{user.id}"

    def format_time(time) = time.utc.strftime("%-d %b %H:%M UTC")

    def routes = @routes ||= Routes.new
  end

  class Routes
    include Rails.application.routes.url_helpers

    delegate :default_url_options, to: :"ActionMailer::Base"
  end
end
