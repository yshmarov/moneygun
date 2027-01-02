# frozen_string_literal: true

class Public::OrganizationsController < ApplicationController
  def index
    discoverable_ids = Organization.discoverable.select(:id)
    user_org_ids = current_user.organizations.select(:id)

    @pagy, @organizations = pagy(
      Organization.kept.where(id: discoverable_ids)
                  .where.not(id: user_org_ids)
                  .with_logo.includes(:memberships)
    )
  end

  def show
    @organization = Organization.discoverable.find(params.expect(:id))
  end
end
