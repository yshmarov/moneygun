# frozen_string_literal: true

# Every project management controller inherits from this one, so switching the module off
# closes its pages, its API endpoints and its assistant tools together.
class Organizations::ProjectManagement::BaseController < Organizations::BaseController
  before_action :require_project_management

  private

  # ApiAccess answers a token's request with the API's own not_found.
  def require_project_management
    raise ActiveRecord::RecordNotFound unless @organization.project_management_enabled?
  end
end
