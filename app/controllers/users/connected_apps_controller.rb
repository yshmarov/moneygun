# frozen_string_literal: true

class Users::ConnectedAppsController < ApplicationController
  before_action :require_connected_apps
  before_action :no_store

  def index
    @connections = connections.includes(:application, :organizations).order(authorized_at: :desc)
  end

  def destroy
    connections.find(params.expect(:id)).revoke!
    redirect_to Mcp.connections_visible_to?(current_user) ? user_connected_apps_path : user_path, status: :see_other
  end

  private

  def connections
    Oauth::Connection.active.where(user: current_user)
  end

  def require_connected_apps
    head :not_found unless Mcp.connections_visible_to?(current_user)
  end
end
