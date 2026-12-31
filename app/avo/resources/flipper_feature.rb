# frozen_string_literal: true

class Avo::Resources::FlipperFeature < Avo::BaseResource
  self.authorization_policy = Admin::ReadOnlyPolicy
  self.visible_on_sidebar = false
  self.model_class = ::Flipper::Adapters::ActiveRecord::Feature
  self.title = :key
  self.default_sort_column = :key
  self.search = {
    query: -> { query.where(::Flipper::Adapters::ActiveRecord::Feature.arel_table[:key].matches("%#{ActiveRecord::Base.sanitize_sql_like(q)}%")) }
  }

  def actions
    action Avo::Actions::EnableFlipperFeature
    action Avo::Actions::DisableFlipperFeature
    action Avo::Actions::EnableFlipperFeatureForActor
    action Avo::Actions::DisableFlipperFeatureForActor
  end

  def fields
    field :id, as: :id
    field :key, as: :text, sortable: true
    field :description, as: :text do
      Flipper::UI.configuration.descriptions_source.call([record.key])[record.key]
    end
    field :state, as: :badge, options: { success: "on", warning: "conditional", neutral: "off" } do
      Flipper[record.key].state.to_s
    end
    field :actors, as: :text do
      Flipper[record.key].actors_value.sort.join(", ")
    end
    field :groups, as: :text do
      Flipper[record.key].groups_value.sort.join(", ")
    end
    field :percentage_of_actors, as: :number, only_on: :show do
      Flipper[record.key].percentage_of_actors_value
    end
    field :updated_at, as: :date_time, sortable: true
  end
end
