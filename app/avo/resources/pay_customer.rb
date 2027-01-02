# frozen_string_literal: true

class Avo::Resources::PayCustomer < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.title = :processor_id
  self.includes = [:owner]
  self.model_class = ::Pay::Customer

  self.search = {
    # Plain Arel, not ransack: Pay's models name no searchable attributes, so ransack raises.
    query: lambda {
      processor_id = ::Pay::Customer.arel_table[:processor_id]
      query.where(id: q).or(query.where(processor_id.matches("%#{ActiveRecord::Base.sanitize_sql_like(q)}%")))
    },
    item: lambda {
      {
        title: record.processor_id
      }
    }
  }

  def fields
    panel do
      field :id, as: :id
      field :processor_id, as: :text, disabled: true
      field :owner, as: :belongs_to, polymorphic_as: :owner, types: [::User], disabled: true
      # Pay::Subscription
      # field :charges, as: :has_many
      # field :charges, as: :has_many, use_resource: Avo::Resources::PayCharge
      # field :subscriptions, as: :has_many

      sidebar do
        field :created_at, as: :date_time, disabled: true, sortable: true
        field :updated_at, as: :date_time, disabled: true, sortable: true
      end
    end
    with_options only_on: :show do
      field :data, as: :text
    end
  end
end
