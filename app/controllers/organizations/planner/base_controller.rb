# frozen_string_literal: true

# Every planner controller inherits from this one, so switching the module off
# closes its pages, its API endpoints and its assistant tools together.
class Organizations::Planner::BaseController < Organizations::BaseController
  before_action :require_planner

  private

  # ApiAccess answers a token's request with the API's own not_found.
  def require_planner
    raise ActiveRecord::RecordNotFound unless @organization.planner_enabled?
  end
end
