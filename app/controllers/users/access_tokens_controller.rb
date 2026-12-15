# frozen_string_literal: true

class Users::AccessTokensController < ApplicationController
  before_action :require_integrations
  before_action :no_store
  rate_limit to: 10, within: 1.minute, only: :create, by: -> { current_user.id },
             with: -> { redirect_to user_access_tokens_path, alert: t("shared.errors.rate_limit") }
  before_action :require_sudo, only: %i[new create destroy]

  def index
    @tokens = current_user.access_tokens.order(created_at: :desc)
  end

  def new
    @token = current_user.access_tokens.new(scopes: default_scopes)
  end

  def create
    @token = current_user.access_tokens.new(params.expect(api_credential: [:name, { scopes: [] }]))
    if @token.save
      render :created, status: :created
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    current_user.access_tokens.find(params.expect(:id)).revoke!
    redirect_to user_access_tokens_path, status: :see_other
  end

  private

  # Read permissions are preselected; write permissions are opt-in.
  def default_scopes
    User::AccessToken::SCOPES.select { it.end_with?(":read") }
  end

  # Revoking stays possible while integrations are stopped, creating does not.
  def require_integrations
    visible = action_name.in?(%w[index destroy]) ? Integrations.tokens_visible_to?(current_user) : Integrations.available_to?(current_user)
    head :not_found unless visible
  end
end
