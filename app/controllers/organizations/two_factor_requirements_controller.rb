# frozen_string_literal: true

class Organizations::TwoFactorRequirementsController < Organizations::BaseController
  before_action { authorize @organization, :update? }
  before_action :require_own_two_factor, only: %i[show create]
  before_action -> { require_sudo(:manage_identity) }

  def show
    @memberships_without_two_factor = @organization.memberships_without_two_factor unless @organization.require_two_factor?
  end

  def create
    @organization.update!(require_two_factor: true)
    redirect_to edit_organization_path(@organization)
  end

  def destroy
    @organization.update!(require_two_factor: false)
    redirect_to edit_organization_path(@organization)
  end

  private

  def require_own_two_factor
    return if @organization.two_factor_requirement_available_to?(current_user)

    redirect_to edit_organization_path(@organization), alert: t("organizations.two_factor_requirements.show.own_two_factor_first")
  end
end
