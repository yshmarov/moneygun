# frozen_string_literal: true

class Avo::Resources::ConnectedApp < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.model_class = ::Oauth::Connection
  self.title = -> { record.application.name }
  self.includes = [:application, :user, { organizations: :owner }]
  self.default_sort_column = :authorized_at
  self.search = {
    query: lambda {
      query.joins(:application).where(::Oauth::Application.arel_table[:name].matches("%#{ActiveRecord::Base.sanitize_sql_like(q)}%"))
    }
  }

  def fields
    field :id, as: :id
    field :application, as: :text, name: "App" do
      record.application.name
    end
    field :user, as: :belongs_to
    field :organizations, as: :text do
      record.organizations.map(&:name).join(", ")
    end
    field :scopes, as: :text, hide_on: :index do
      record.scopes.join(", ")
    end
    field :authorized_at, as: :date_time, sortable: true, hide_on: :index
    field :expires_at, as: :date_time, sortable: true
    field :revoked_at, as: :date_time, sortable: true
    field :last_used_at, as: :date_time, sortable: true
    field :last_refused_at, as: :date_time, hide_on: :index
    field :last_refusal_code, as: :text, hide_on: :index
  end
end
