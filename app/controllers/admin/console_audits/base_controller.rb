# frozen_string_literal: true

# Parent of the Audits1984 engine's controllers. AdminConstraint
# already gates the mount; the engine still asks for an auditor.
class Admin::ConsoleAudits::BaseController < ApplicationController
  private

  def find_current_auditor
    Current.user if Current.user&.admin_access?
  end
end
