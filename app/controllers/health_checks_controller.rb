# frozen_string_literal: true

# The health dashboard's verdict (config/allgood.rb) for an uptime monitor, which
# has no admin session. Names the failing checks only: a check's message can
# quote data, so the reason goes to the server log (config/initializers/allgood.rb).
class HealthChecksController < Allgood::HealthcheckController
  # The monitor's bearer token is not an API token, which ApiAccess would demand.
  skip_before_action :authenticate_api_request
  allow_unauthenticated_access
  before_action :authenticate_monitor

  def show
    UptimeMonitorWatchJob.seen!
    @results = run_checks
    failing = @results.reject { it[:success] }.pluck(:name)

    response.headers["Cache-Control"] = "no-store"
    render json: { status: failing.empty? ? "ok" : "error", failing: }, status: failing.empty? ? :ok : :service_unavailable
  end

  private

  def authenticate_monitor
    token = ENV.fetch("UPTIME_MONITOR_TOKEN", nil)
    return head :not_found if token.blank?

    authenticate_or_request_with_http_token { |given, _| ActiveSupport::SecurityUtils.secure_compare(given, token) }
  end
end
