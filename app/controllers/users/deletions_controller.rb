# frozen_string_literal: true

# The page in front of closing an account; see Organizations::DeletionsController.
class Users::DeletionsController < ApplicationController
  before_action :require_deletable
  before_action -> { require_sudo(:delete_account) }

  def show
    @organizations = current_user.organizations.where(memberships: { deactivated_at: nil }).order(:name)
  end

  private

  def require_deletable
    reasons = current_user.undeletable_reasons
    return if reasons.empty?

    redirect_to user_path, alert: helpers.blocking_reasons_sentence(reasons, scope: "users.security.delete_account_disabled")
  end
end
