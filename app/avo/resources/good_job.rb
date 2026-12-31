# frozen_string_literal: true

# No serialized_params: job arguments can carry what a job was handed, a mail's body included.
class Avo::Resources::GoodJob < Avo::BaseResource
  STATUSES = %w[queued running scheduled retried succeeded discarded finished unfinished].freeze

  self.authorization_policy = Admin::ReadOnlyPolicy
  self.visible_on_sidebar = false
  self.model_class = ::GoodJob::Job
  self.title = :job_class
  self.default_sort_column = :created_at
  self.search = {
    help: -> { "Type a status (#{Avo::Resources::GoodJob::STATUSES.join(', ')}), or part of the job class, queue or error." },
    query: lambda {
      next query.public_send(q) if Avo::Resources::GoodJob::STATUSES.include?(q)

      table = ::GoodJob::Job.arel_table
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(q)}%"
      query.where(%i[job_class queue_name error].map { table[it].matches(pattern) }.inject(:or))
    }
  }

  def actions
    action Avo::Actions::RetryGoodJob
    action Avo::Actions::RunGoodJobNow
    action Avo::Actions::DiscardGoodJob
  end

  def fields
    field :id, as: :id
    field :job_class, as: :text
    field :queue_name, as: :text
    field :status, as: :badge,
                   options: { success: "succeeded", danger: "discarded", warning: "retried", info: %w[running queued scheduled] } do
      record.status.to_s
    end
    field :executions_count, as: :number
    field :error, as: :textarea, only_on: :show
    field :priority, as: :number, only_on: :show
    field :cron_key, as: :text, only_on: :show
    field :scheduled_at, as: :date_time, sortable: true
    field :performed_at, as: :date_time, only_on: :show
    field :finished_at, as: :date_time, sortable: true
    field :created_at, as: :date_time, sortable: true
  end
end
