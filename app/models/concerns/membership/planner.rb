# frozen_string_literal: true

# The planner module's side of a membership.
module Membership::Planner
  extend ActiveSupport::Concern

  included do
    has_many :planner_projects, class_name: "::Planner::Project", dependent: :restrict_with_error
  end
end
