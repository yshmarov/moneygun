# frozen_string_literal: true

# Text an AI client reads could talk it into deleting a customer, so only a person does that.
class Admin::OrganizationPolicy < Admin::ResourcePolicy
  def destroy? = super && Avo::Current.interface != :mcp
end
