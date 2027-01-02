# frozen_string_literal: true

# Read-only configuration. The signing secret is a secret, and a webhook URL's path
# often carries the receiver's own key, so only its host is shown.
class Avo::Resources::WebhookEndpoint < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.title = :name
  self.includes = [:owner]
  self.default_sort_column = :created_at
  self.search = {
    query: -> { query.where(::WebhookEndpoint.arel_table[:name].matches("%#{ActiveRecord::Base.sanitize_sql_like(q)}%")) }
  }

  def fields
    panel do
      field :id, as: :id
      field :name, as: :text, disabled: true
      field :owner, as: :belongs_to, polymorphic_as: :owner, types: [::Organization], name: "Organization", disabled: true
      field :host, as: :text, disabled: true do
        URI.parse(record.url.to_s).host
      rescue URI::InvalidURIError
        nil
      end
      field :enabled, as: :boolean, disabled: true
      field :events, as: :text, disabled: true do
        Array(record.events).join(", ")
      end
      field :failure_started_at, as: :date_time, name: "Failing since", disabled: true, sortable: true

      sidebar do
        field :created_at, as: :date_time, disabled: true, sortable: true
      end
    end
  end
end
