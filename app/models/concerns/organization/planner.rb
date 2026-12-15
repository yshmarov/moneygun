# frozen_string_literal: true

# The planner module's side of an organization.
module Organization::Planner
  extend ActiveSupport::Concern

  included do
    # Leading colons: inside Organization, Planner is this concern.
    has_many :planner_projects, class_name: "::Planner::Project", dependent: :destroy
  end

  # The flag stops the module, for everyone or for one organization
  # (Organization;<id>), so a missing flag row can never switch it off.
  def planner_enabled?
    !Flipper.enabled?(:planner_disabled, self)
  end
end
