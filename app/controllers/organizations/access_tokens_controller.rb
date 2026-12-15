# frozen_string_literal: true

class Organizations::AccessTokensController < Organizations::BaseController
  before_action :require_integrations
  before_action -> { authorize @organization, :update? }
  rate_limit to: 10, within: 1.minute, only: :create, by: -> { Current.organization.id },
             with: -> { redirect_to organization_access_tokens_path(@organization), alert: t("shared.errors.rate_limit") }
  before_action :require_sudo, only: %i[new create destroy]

  def index
    @tokens = @organization.access_tokens.order(created_at: :desc)
    @token_creators = @organization.audit_logs.where(action: "integration.token_created")
                                   .where("metadata ->> 'token_type' = ?", "organization")
                                   .where("metadata ->> 'token_id' IN (?)", @tokens.map(&:to_param))
                                   .pluck(Arel.sql("metadata ->> 'token_id'"), Arel.sql("COALESCE(NULLIF(metadata ->> 'actor_name', ''), metadata ->> 'actor_email')"))
                                   .to_h
  end

  def new
    @token = @organization.access_tokens.new(scopes: default_scopes)
  end

  def create
    @token = @organization.access_tokens.new(params.expect(api_credential: [:name, { scopes: [] }]))
    if @token.save
      render :created, status: :created
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    @organization.access_tokens.find(params.expect(:id)).revoke!
    redirect_to organization_access_tokens_path(@organization), status: :see_other
  end

  private

  def default_scopes
    Organization::AccessToken::SCOPES.select { it.end_with?(":read") }
  end

  def require_integrations
    visible = action_name.in?(%w[index destroy]) ? Integrations.organization_settings_visible_to?(Current.membership) : Integrations.enabled?(@organization)
    head :not_found unless visible
  end
end
