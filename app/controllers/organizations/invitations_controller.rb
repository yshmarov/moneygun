# frozen_string_literal: true

class Organizations::InvitationsController < Organizations::BaseController
  RATE_LIMIT_PER_HOUR = 30

  allow_api_access :index, scope: "members:read"
  allow_api_access :create, scope: "members:write", via: :post
  allow_api_access :destroy, scope: "members:write", via: :delete
  allow_api_access :resend, scope: "members:write", via: :post
  wrap_parameters false

  before_action -> { head :not_acceptable unless Current.access_token }, only: :index
  before_action :enforce_rate_limit, only: :create
  before_action :set_invitation, only: %i[destroy resend]

  # Pending invitations are listed on the members page; this list is for the API.
  def index
    authorize_api Invitation, :create?
    raise Integrations::InvalidRequest unless request.query_parameters.except("cursor", "limit", "format").empty?

    collection = Integrations::Collection.new(@organization.invitations.pending, params, context: "invitations:#{Current.access_token.reference}:#{@organization.to_param}")
    invitations = collection.records.map { Integrations::MembershipRepresentation.invitation(it) }
    next_url = organization_invitations_url(@organization, cursor: collection.next_cursor, limit: params[:limit], format: :json)
    render_api_list(invitations, collection:, next_url:)
  end

  def new
    authorize Invitation
    @invitation = @organization.invitations.new(role: "member")
  end

  def create
    authorize_api Invitation
    @invitation = @organization.invitations.new(invitation_params)
    @invitation.invited_by = current_user

    if @invitation.save
      @invitation.log_created!(actor: Current.membership)
      @invitation.deliver
      return render json: Integrations::MembershipRepresentation.invitation(@invitation), status: :created if Current.access_token

      respond_to do |format|
        format.html { redirect_to after_invite_path(tab: "pending") }
        format.turbo_stream { render turbo_stream: turbo_stream.visit(after_invite_path(tab: "pending")) }
      end
    elsif Current.access_token
      api_validation_failed(@invitation)
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    authorize_api @invitation
    @invitation.revoke!(actor: Current.membership)
    return head :no_content if Current.access_token

    redirect_to organization_memberships_path(@organization, tab: "pending")
  rescue Invitation::TransitionError
    return api_error("not_found", :not_found) if Current.access_token

    redirect_to organization_memberships_path(@organization, tab: "pending"), alert: t(".unavailable")
  end

  def resend
    authorize_api @invitation, :create?

    if @invitation.resendable?
      @invitation.resend!
      return render json: Integrations::MembershipRepresentation.invitation(@invitation) if Current.access_token

      redirect_to organization_memberships_path(@organization, tab: "pending"), notice: t(".success")
    elsif Current.access_token
      api_error("rate_limited", :too_many_requests)
    else
      redirect_to organization_memberships_path(@organization, tab: "pending"), alert: t(".cooldown")
    end
  end

  private

  # The API identifies an invitation by its obfuscated ID; its token is an acceptance credential.
  def set_invitation
    invitations = @organization.invitations.pending
    @invitation = Current.access_token ? invitations.find(params.expect(:id)) : invitations.find_by!(token: params.expect(:id))
  end

  def invitation_params
    return api_body("invitation", { "email" => [String], "role" => [String] }) if Current.access_token

    params.expect(invitation: %i[email role])
  end

  def enforce_rate_limit
    return if @organization.invitations.where(created_at: 1.hour.ago..).count < RATE_LIMIT_PER_HOUR

    skip_authorization
    return api_error("rate_limited", :too_many_requests) if Current.access_token

    redirect_to after_invite_path, alert: t("organizations.invitations.create.rate_limited", limit: RATE_LIMIT_PER_HOUR)
  end

  # The invite modal opens from the members page and from the onboarding step;
  # send the admin back to whichever they came from.
  def after_invite_path(tab: nil)
    if params[:return_to] == "onboarding"
      organization_onboarding_team_path(@organization)
    else
      organization_memberships_path(@organization, tab: tab)
    end
  end
end
