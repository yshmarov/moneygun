# frozen_string_literal: true

class Organizations::AssistantAccessesController < Organizations::BaseController
  before_action { authorize @organization, :update? }

  def create
    @organization.update!(assistants_allowed: true)
    redirect_to organization_connected_apps_path(@organization)
  end

  def destroy
    @organization.forbid_assistants!
    redirect_to organization_connected_apps_path(@organization)
  end
end
