# frozen_string_literal: true

# The page in front of deleting an organization. The sudo code is asked here,
# on the way in, because a code asked after the click leaves the person back on
# the page they started from, with nothing deleted and the click to repeat.
class Organizations::DeletionsController < Organizations::BaseController
  before_action { authorize @organization, :destroy? }
  before_action :require_deletable
  before_action -> { require_sudo(:destroy_organization) }

  def show
    @purge_after_days = Rails.application.config_for(:settings).fetch(:organization_purge_after_days, 30)
  end

  private

  def require_deletable
    return if @organization.undeletable_reasons.empty?

    redirect_to edit_organization_path(@organization), alert: t("organizations.destroy.has_active_subscription")
  end
end
