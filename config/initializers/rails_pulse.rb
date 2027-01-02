# frozen_string_literal: true

RailsPulse.configure do |config|
  config.enabled = !Rails.env.test?
  config.async = !Rails.env.test?

  config.mount_path = "/pulse"
  config.authentication_enabled = true
  # The dashboard is mounted behind AdminConstraint, which leaves its verdict
  # on the request.
  config.authorize = ->(controller) { controller.request.env[AdminConstraint::KEY] == true }

  config.track_exceptions = false
  config.track_jobs = false
  config.capture_actual_sql = false
  config.capture_job_arguments = false
  config.store_full_details = { above_threshold: :slow, sample_rate_below: 0.05 } unless Rails.env.test?
  config.ignored_routes = [%r{\A/rails/active_storage/}, "/up", "/health"]
end

# Rails Pulse guesses parameter values from path segments, which can leave
# tokens in unmatched URLs. Its operation labels can include URLs and keys.
module RailsPulseRequestPrivacy
  private

  def build_tracking_data(request, ...)
    data = super
    data[:path] = recorded_path(request, data[:status])
    data[:request_uuid] = RailsPulse::Current.rails_pulse_request_id if data.key?(:request_uuid)
    data[:operations].each do |operation|
      type = operation[:operation_type]
      operation[:label] = type if %w[cache_read cache_write http storage].include?(type)
    end
    data
  end

  # A mounted engine reports its patterns without the mount path, and a 404
  # inside one reports the mount path itself, which passes for the engine's
  # home page and makes the dashboard ask for a route backfill.
  def recorded_path(request, status)
    pattern = request.route_uri_pattern&.delete_suffix("(.:format)")
    controller = request.controller_instance
    return "#{request.engine_script_name(controller._routes)}#{pattern}".chomp("/").presence || "/" if controller

    status == 404 ? "/:unmatched" : pattern || "/:unmatched"
  end
end

RailsPulse::Middleware::RequestCollector.prepend(RailsPulseRequestPrivacy)
