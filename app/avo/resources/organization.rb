# frozen_string_literal: true

class Avo::Resources::Organization < Avo::BaseResource
  self.authorization_policy = Admin::OrganizationPolicy
  self.title = lambda {
    [record.id, record.name].join("/")
  }
  self.attachments = [:logo]
  self.search = {
    query: -> { query.ransack(id_eq: q, name_i_cont: q, m: "or").result(distinct: false) },
    item: lambda {
      {
        title: [record.id, record.name].join(" ")
      }
    }
  }

  def fields
    panel do
      field :id, as: :id
      field :subscription_status, as: :text do
        helpers.subscription_status_label(record)
      end
      field :logo, as: :file, is_image: true
      field :name, as: :text, sortable: true
      field :admin_granted_access, as: :boolean
      field :owner, as: :belongs_to

      sidebar do
        field :created_at, as: :date_time, disabled: true
        field :updated_at, as: :date_time, disabled: true
      end
    end

    tabs title: "Billing" do
      field :pay_subscriptions, as: :has_many, name: "Subscriptions", use_resource: Avo::Resources::PaySubscription
      field :pay_customers, as: :has_many
      field :pay_charges, as: :has_many, name: "Charges", use_resource: Avo::Resources::PayCharge
    end

    tabs do
      field :memberships, as: :has_many,
                          attach_scope: lambda {
                            query.where.not(id: parent.memberships.select(:id)).order(created_at: :desc)
                          }
      field :users, as: :has_many, through: :memberships,
                    attach_scope: lambda {
                      query.where.not(id: parent.memberships.select(:user_id)).order(email: :asc)
                    }
    end
  end

  self.avatar = {
    source: lambda {
      if view.nil? || view.index?
        ActionController::Base.helpers.asset_path("logo.png")
      else
        record.logo
      end
    }
  }
end
