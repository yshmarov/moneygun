# frozen_string_literal: true

module CurrentTimezone
  extend ActiveSupport::Concern

  included do
    around_action :set_current_timezone
    helper_method :timezone_from_cookie

    etag { timezone_from_cookie&.tzinfo&.name }
  end

  private

  def set_current_timezone(&)
    Time.use_zone(Current.access_token ? "UTC" : (timezone_from_cookie || Time.zone), &)
  end

  def timezone_from_cookie
    @timezone_from_cookie ||= begin
      timezone = cookies[:timezone]
      ActiveSupport::TimeZone[timezone] if timezone.present?
    end
  end
end
