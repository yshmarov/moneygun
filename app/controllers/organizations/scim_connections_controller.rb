# frozen_string_literal: true

class Organizations::ScimConnectionsController < Organizations::BaseController
  before_action :set_connection

  def show
    authorize policy_record
    return if require_sudo(:manage_identity)

    @generated_token = flash[:generated_token]
  end

  def create
    authorize policy_record, :create?
    return if require_sudo(:manage_identity)

    connection = @organization.create_scim_connection!(connection_params)
    redirect_to organization_scim_connection_path(@organization), flash: { generated_token: connection.token }
  end

  # @connection is nil when another admin removed it from a page still open here.
  def update
    authorize policy_record
    return if require_sudo(:manage_identity)
    return redirect_to organization_scim_connection_path(@organization) unless @connection

    token = @connection.regenerate_token! if ActiveModel::Type::Boolean.new.cast(params[:regenerate])
    if @connection.update(connection_params)
      redirect_to organization_scim_connection_path(@organization), flash: { generated_token: token }
    else
      render :show, status: :unprocessable_content
    end
  end

  def destroy
    authorize policy_record
    return if require_sudo(:manage_identity)
    return redirect_to organization_scim_connection_path(@organization) unless @connection

    @connection.destroy!
    redirect_to organization_scim_connection_path(@organization)
  end

  private

  def set_connection
    @connection = @organization.scim_connection
  end

  def policy_record
    @connection || ScimConnection.new(organization: @organization)
  end

  def connection_params
    params.permit(scim_connection: %i[enabled default_membership_role]).fetch(:scim_connection, {})
  end
end
