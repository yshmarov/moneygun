# frozen_string_literal: true

class Users::InvitationsController < ApplicationController
  layout "centered", only: :show
  skip_before_action :require_onboarding
  allow_unauthenticated_access only: :show
  allow_api_access :index, scope: "invitations:respond"
  allow_api_access :accept, scope: "invitations:respond", via: :patch
  allow_api_access :decline, scope: "invitations:respond", via: :patch

  before_action -> { api_error("not_found", :not_found) unless Integrations.available_to?(current_user) }, if: -> { Current.access_token }
  before_action :set_invitation, only: %i[accept decline]

  def index
    @invitations = current_user.received_invitations.pending.includes(:organization)
    return unless Current.access_token

    render_api_list(@invitations.map do |invitation|
      id = Invitation.encode_id(invitation.id)
      Integrations::MembershipRepresentation.received_invitation(invitation)
                                            .merge(accept_url: accept_user_invitation_url(id, format: :json), decline_url: decline_user_invitation_url(id, format: :json))
    end)
  end

  def show
    return redirect_to_sign_in_with_prefill unless authenticated?

    @invitation = current_user.received_invitations.pending.find_by(token: params.expect(:id))

    if @invitation
      authorize @invitation
      @organization = @invitation.organization
    else
      # An admin who revoked and resent an invitation leaves the first link in
      # the inbox; the valid one is among the person's pending invitations.
      redirect_to path_after_invitation, alert: t(".unavailable")
    end
  end

  def accept
    authorize @invitation
    organization = @invitation.organization
    @invitation.accept!(actor_user: current_user)
    return render json: Integrations::MembershipRepresentation.call(organization.memberships.find_by!(user: current_user)) if Current.access_token

    redirect_to organization_dashboard_path(organization)
  rescue Invitation::TransitionError
    return api_error("invitation_unavailable", :conflict) if Current.access_token

    redirect_to user_invitations_path, alert: t(".unavailable")
  end

  def decline
    authorize @invitation
    @invitation.decline!(actor_user: current_user)
    return head :no_content if Current.access_token

    redirect_to path_after_invitation
  rescue Invitation::TransitionError
    return api_error("invitation_unavailable", :conflict) if Current.access_token

    redirect_to user_invitations_path, alert: t(".unavailable")
  end

  private

  # The API identifies an invitation by its obfuscated ID; its token is an acceptance credential.
  def set_invitation
    invitations = current_user.received_invitations.pending
    @invitation = Current.access_token ? invitations.find(params.expect(:id)) : invitations.find_by!(token: params.expect(:id))
  end

  def redirect_to_sign_in_with_prefill
    invitation = Invitation.pending.find_by(token: params.expect(:id))
    session[:prefill_email_address] = invitation.email if invitation
    session[:return_to_after_authenticating] = request.url
    redirect_to new_session_path
  end

  def path_after_invitation
    next_invitation = current_user.received_invitations.pending.first
    next_invitation ? user_invitation_path(next_invitation) : default_authenticated_path
  end
end
