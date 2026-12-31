# frozen_string_literal: true

class Avo::Resources::ReferReferral < Avo::BaseResource
  self.authorization_policy = Admin::ResourcePolicy
  # self.includes = []
  # self.attachments = []
  self.model_class = ::Refer::Referral
  # self.search = {
  #   query: -> { query.ransack(id_eq: params[:q], m: "or").result(distinct: false) }
  # }
  self.visible_on_sidebar = false

  def fields
    field :id, as: :id
    field :referral_code_id, as: :number
    field :completed_at, as: :date_time
    field :referrer, as: :belongs_to, polymorphic_as: :referrer, types: [User]
    field :referee, as: :belongs_to, polymorphic_as: :referee, types: [User]
    # field :referral_code, as: :belongs_to
  end
end
