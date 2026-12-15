# frozen_string_literal: true

# The project management module's side of an organization.
module Organization::ProjectManagement
  extend ActiveSupport::Concern

  included do
    # Leading colons: inside Organization, ProjectManagement is this concern.
    has_many :project_management_projects, class_name: "::ProjectManagement::Project", dependent: :destroy
  end

  # The flag stops the module, for everyone or for one organization
  # (Organization;<id>), so a missing flag row can never switch it off.
  def project_management_enabled?
    !Flipper.enabled?(:project_management_disabled, self)
  end
end
