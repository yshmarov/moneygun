# frozen_string_literal: true

class SearchController < ApplicationController
  def index
    query = params.dig(:search, :query)
    @organizations = if query.present?
                       user_org_ids = current_user.organizations.select(:id)
                       discoverable_ids = Organization.discoverable.select(:id)

                       Organization.kept.where(id: user_org_ids)
                                   .or(Organization.kept.where(id: discoverable_ids))
                                   .with_logo.includes(:memberships)
                                   .where("name ILIKE ?", "%#{Organization.sanitize_sql_like(query)}%")
                     else
                       Organization.none
                     end
  end
end
