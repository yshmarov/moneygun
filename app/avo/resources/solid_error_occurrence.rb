# frozen_string_literal: true

# No context: it holds whatever the failing code reported, which can include customer data.
class Avo::Resources::SolidErrorOccurrence < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.model_class = ::SolidErrors::Occurrence
  self.visible_on_sidebar = false
  self.includes = [:error]
  self.default_sort_column = :created_at

  def fields
    field :id, as: :id
    field :error, as: :belongs_to, use_resource: Avo::Resources::SolidError
    field :backtrace, as: :textarea, only_on: :show
    field :created_at, as: :date_time, sortable: true
  end
end
