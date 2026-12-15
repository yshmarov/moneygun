# frozen_string_literal: true

class Organizations::BaseController < ApplicationController
  include OrganizationAgreements
  include OrganizationTwoFactor

  before_action :no_store

  # the order of the before_actions is important
  before_action :set_organization
  # before_action :authorize_membership!
  before_action :set_current_membership
  before_action :require_organization_two_factor
  before_action :require_organization_agreement
  # ensure Pundit "authorize" is called for every controller action
  after_action :verify_authorized

  # def authorize_membership!
  #   redirect_to root_path, alert: I18n.t("shared.errors.not_authorized") unless @organization.users.include?(current_user)
  #   raise Pundit::NotAuthorizedError unless @organization.users.include?(current_user)
  # end

  # def authorize_organization_admin!
  #   redirect_to organization_path(@organization), alert: I18n.t("shared.errors.not_authorized") unless Current.membership.admin?
  #   raise Pundit::NotAuthorizedError unless Current.membership.admin?
  # end

  def authorize_organization_owner!
    redirect_to organization_path(@organization), alert: I18n.t("shared.errors.not_authorized") unless @organization.owner?(current_user)
  end

  def require_subscription
    return if Current.organization.has_access?

    flash[:alert] = t("shared.errors.not_subscribed")
    redirect_to organization_subscriptions_url(Current.organization)
  end

  private

  def set_organization
    @organization = current_user.organizations.where(memberships: { deactivated_at: nil }).find(params.expect(:organization_id))
  rescue ActiveRecord::RecordNotFound
    redirect_to organizations_path, alert: t("shared.errors.not_authorized")
  end

  def set_current_membership
    Current.membership = current_user.memberships.active.find_by(organization: @organization)
    Current.organization = Current.membership&.organization
    return if Current.membership

    redirect_to default_authenticated_path, alert: t("shared.errors.not_authorized")
  end

  def pundit_user
    Current.membership
  end
end
