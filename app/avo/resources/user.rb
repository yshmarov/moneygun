# frozen_string_literal: true

class Avo::Resources::User < Avo::BaseResource
  self.authorization_policy = Admin::ResourcePolicy
  self.title = :email
  self.includes = %i[organizations memberships]
  self.search = {
    query: -> { query.ransack(id_eq: q, email_i_cont: q, m: "or").result(distinct: false) },
    item: lambda {
      {
        title: [record.id, record.email].join("/")
      }
    }
  }

  def filters
    filter Avo::Filters::UserFlags
  end

  def actions
    action Avo::Actions::CompleteUserOnboarding
    action Avo::Actions::BanUser
    action Avo::Actions::UnbanUser
  end

  def fields
    panel do
      field :id, as: :id
      field :email, as: :text, disabled: true, sortable: true
      field :campaign_attribution, as: :text, only_on: :show, name: ::User.human_attribute_name(:campaign_attribution) do
        record.campaign_attribution.map { |key, value| "#{key.delete_prefix('utm_')}: #{value}" }.join(" · ")
      end
      # Text an agent reads (a signup name, a note) could talk it into granting admin.
      field :admin, as: :boolean, sortable: true, disabled: -> { Avo::Current.interface == :mcp }
      field :email_verified_at, as: :date_time, disabled: true
      field :onboarding_completed_at, as: :date_time, disabled: true
      field :banned_at, as: :date_time, disabled: true, sortable: true
      sidebar do
        field :created_at, as: :date_time, disabled: true
        field :updated_at, as: :date_time, disabled: true
      end
    end

    tabs do
      field :memberships, as: :has_many,
                          attach_scope: lambda {
                            query.where.not(id: parent.memberships.select(:id)).order(created_at: :desc)
                          }
      field :organizations, as: :has_many, through: :memberships,
                            attach_scope: lambda {
                              query.where.not(id: parent.memberships.select(:organization_id)).order(name: :asc)
                            }
      field :owned_organizations, as: :has_many
    end

    field :referrals, as: :has_many
  end
end
