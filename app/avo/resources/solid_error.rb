# frozen_string_literal: true

class Avo::Resources::SolidError < Avo::BaseResource
  STATUSES = %w[resolved unresolved].freeze

  self.authorization_policy = Admin::ReadOnlyPolicy
  self.visible_on_sidebar = false
  self.model_class = ::SolidErrors::Error
  self.title = :exception_class
  self.default_sort_column = :updated_at
  self.search = {
    help: -> { "Type unresolved or resolved to filter by status, or part of the class, message or source." },
    query: lambda {
      next query.public_send(q) if Avo::Resources::SolidError::STATUSES.include?(q)

      table = ::SolidErrors::Error.arel_table
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(q)}%"
      query.where(%i[exception_class message source].map { table[it].matches(pattern) }.inject(:or))
    }
  }

  def actions
    action Avo::Actions::ResolveSolidError
    action Avo::Actions::ReopenSolidError
  end

  def fields
    field :id, as: :id
    field :exception_class, as: :text
    field :message, as: :text
    field :severity, as: :badge, options: { danger: "error", warning: "warning", info: "info" }
    field :status, as: :badge, options: { danger: "unresolved", success: "resolved" } do
      record.status.to_s
    end
    field :source, as: :text, only_on: :show
    field :occurrences_count, as: :number, only_on: :show do
      record.occurrences.count
    end
    field :latest_backtrace, as: :textarea, only_on: :show do
      record.occurrences.order(:id).last&.backtrace
    end
    field :resolved_at, as: :date_time, sortable: true
    field :created_at, as: :date_time, sortable: true
    field :updated_at, as: :date_time, sortable: true
    field :occurrences, as: :has_many, use_resource: Avo::Resources::SolidErrorOccurrence
  end
end
