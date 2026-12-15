# frozen_string_literal: true

# The organization itself, renamed through the API. The settings page keeps its
# own form; this resource exists so the organization-scoped API checks apply.
class Organizations::ProfilesController < Organizations::BaseController
  allow_api_access :update, scope: "organizations:write", via: :patch
  wrap_parameters false
  before_action -> { head :not_acceptable unless Current.access_token }

  def update
    authorize_api @organization, :update?
    if @organization.update(api_body("organization", { "name" => [String] }))
      render json: { id: @organization.to_param, name: @organization.name }
    else
      api_validation_failed(@organization)
    end
  end
end
