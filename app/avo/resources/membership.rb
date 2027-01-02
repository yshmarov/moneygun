# frozen_string_literal: true

class Avo::Resources::Membership < Avo::BaseResource
  self.authorization_policy = Admin::ResourcePolicy
  self.title = lambda {
    [record.id, record.user.email, record.organization.name].join(" / ")
  }
  self.includes = %i[organization user]
  self.visible_on_sidebar = false

  def fields
    panel do
      field :id, as: :id
      field :role, as: :select, enum: ::Membership.roles, sortable: true
      field :organization, as: :belongs_to, disabled: true
      field :user, as: :belongs_to, disabled: true

      sidebar do
        field :created_at, as: :date_time, disabled: true
        field :updated_at, as: :date_time, disabled: true
      end
    end
  end
end
