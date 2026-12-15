# frozen_string_literal: true

class Organizations::ConnectedAppsController < Organizations::BaseController
  before_action -> { head :not_found unless Current.membership.admin? }
  before_action -> { authorize Oauth::Connection }

  def index
    @connections = connections.includes(:application, :user).order(authorized_at: :desc)
    @memberships = @organization.memberships.where(user_id: @connections.map(&:user_id)).index_by(&:user_id)
  end

  def destroy
    connections.find(params.expect(:id)).revoke_for!(@organization)
    redirect_to organization_connected_apps_path(@organization), status: :see_other
  end

  private

  def connections
    Oauth::Connection.active.reaching(@organization)
  end
end
