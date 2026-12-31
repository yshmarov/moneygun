# frozen_string_literal: true

class OrganizationsController < ApplicationController
  include OrganizationPrefill
  include OrganizationAgreements
  include OrganizationTwoFactor

  allow_api_access :create, scope: "organizations:create", via: :post
  before_action :require_api_creation_access, only: :create, if: -> { Current.access_token.present? }

  layout "centered", only: %i[new create]

  before_action :set_organization, only: %i[show edit update destroy]
  before_action :require_organization_two_factor, only: %i[show edit update destroy]
  before_action :require_organization_agreement, only: %i[show edit update destroy]
  before_action -> { require_sudo(:delete_organization) }, only: :destroy

  def index
    organizations = current_user.active_organizations
    @pagy, @organizations = pagy(organizations.with_logo.includes(:memberships))
  end

  # Lazy frame inside the switcher menu, so listing organizations costs nothing until it opens.
  def switcher
    return head :not_found unless turbo_frame_request?

    from = params.expect(:from) if params[:from].present?
    @switch = OrganizationSwitch.new(from: from)
    @organizations = current_user.active_organizations.with_logo.reject { |organization| organization.to_param == @switch.current_id }
    render layout: false
  end

  # The hub: who the organization is, and links to everything that manages it.
  def show; end

  def new
    @organization = Organization.new

    if params[:website].present?
      prefill_organization_from_website(@organization, params[:website])
      @show_form = true
    elsif params[:skip].present?
      @show_form = true
    end
  end

  def edit; end

  def create
    @organization = Organization.new(organization_params)
    @organization.owner = current_user

    return create_through_api if Current.access_token

    if @organization.save
      session[:organization_onboarding_id] = @organization.id
      redirect_to organization_dpa_agreement_path(@organization)
    else
      @show_form = true
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @organization.update(organization_params)
      flash[:temporary_notice] = t(".success")
      respond_to do |format|
        format.html { redirect_to edit_organization_path(@organization) }
      end
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    reasons = @organization.undeletable_reasons
    if reasons.any?
      redirect_to organization_path(@organization), alert: helpers.blocking_reasons_sentence(reasons, scope: "organizations.edit.destroy_disabled")
    elsif @organization.erase!
      redirect_to organizations_path
    else
      redirect_to organization_path(@organization), alert: t(".error")
    end
  end

  private

  def set_organization
    @organization = current_user.active_organizations.find(params.expect(:id))
    Current.membership = current_user.memberships.active.find_by(organization: @organization)
    Current.organization = Current.membership&.organization
    authorize @organization
  rescue ActiveRecord::RecordNotFound
    redirect_to default_authenticated_path, alert: t("shared.errors.not_authorized")
  end

  def create_through_api
    saved = @organization.transaction do
      @organization.save.tap do |persisted|
        next unless persisted

        Current.organization = @organization
        Current.membership = @organization.membership_for(current_user)
        # The person asked for this organization through the assistant, so it joins the connection.
        Current.access_token.add_organization!(@organization) if Current.assistant_connection?
        Integrations.audit!("integration.organization_created", **Current.access_token.audit_reference)
      end
    end
    return api_validation_failed(@organization) unless saved

    render json: { id: @organization.to_param, name: @organization.name, membership_id: Current.membership.to_param, **api_organization_links(@organization) },
           status: :created, location: organization_url(@organization)
  end

  def require_api_creation_access
    # A newcomer's connection creates the person's first organization.
    return api_error("not_found", :not_found) unless Current.assistant_connection? || Integrations.available_to?(current_user)

    api_error("rate_limited", :too_many_requests) unless api_rate_limit("organization-create:user:#{current_user.id}", 10)
  end

  def organization_params
    return api_body("organization", { "name" => [String] }) if Current.access_token

    uploads_only(params.expect(organization: %i[name logo privacy_setting website]), @organization, :logo)
  end

  def pundit_user
    Current.membership || super
  end
end
