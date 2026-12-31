# frozen_string_literal: true

class Avo::Filters::SubscriptionStatus < Avo::Filters::MultipleSelectFilter
  self.name = "Status"

  STATUSES = %w[active trialing past_due incomplete paused canceled unpaid incomplete_expired].freeze

  def apply(_request, query, values) = query.where(status: values & STATUSES)

  def options = STATUSES.index_with(&:humanize)
end
