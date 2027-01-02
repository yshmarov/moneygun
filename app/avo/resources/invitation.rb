# frozen_string_literal: true

class Avo::Resources::Invitation < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.model_class = ::Admin::Invitation
  self.title = :email
  self.includes = [:invited_by, { organization: :owner }]
  self.default_sort_column = :created_at
  self.search = {
    query: -> { query.where(::Invitation.arel_table[:email].matches("%#{ActiveRecord::Base.sanitize_sql_like(q)}%")) }
  }

  def actions
    action Avo::Actions::ResendInvitation
    action Avo::Actions::RevokeInvitation
  end

  def fields
    field :id, as: :id
    field :email, as: :text, sortable: true
    field :role, as: :text
    field :organization, as: :belongs_to
    field :invited_by, as: :belongs_to, use_resource: Avo::Resources::User
    field :status, as: :badge, options: { success: "pending", danger: "expired" } do
      record.expired? ? "expired" : "pending"
    end
    field :expires_at, as: :date_time, sortable: true
    field :last_sent_at, as: :date_time
    field :created_at, as: :date_time, sortable: true
  end
end
