# frozen_string_literal: true

# The project management module's side of a membership.
module Membership::ProjectManagement
  extend ActiveSupport::Concern

  included do
    has_many :project_management_projects, class_name: "::ProjectManagement::Project", dependent: :restrict_with_error
  end
end
