# frozen_string_literal: true

# Names every column it returns: the raw SQL, query plans and backtraces Rails Pulse has room for
# can hold values. A percentile belongs to one period, so a call reads one period, never a range.
class RailsPulseTool < Avo::McpServer::Tool
  PERIODS = { "hour" => 1.hour, "day" => 1.day, "week" => 1.week, "month" => 1.month }.freeze
  SORTS = { "total_time" => :total_duration, "p95" => :p95_duration }.freeze

  tool_name "rails_pulse"
  capability "avo:read"

  description <<~DESC
    Report how fast the production app answers, as Rails Pulse records it (/pulse): the slowest routes and normalized SQL queries of one finished hour, day, week or month (UTC), with counts, average, p95 and server errors. Use it to investigate a slow page: find the route, then call again with `route` to see where its time goes.

    summarized: false means that period was never rolled up, so empty lists do not mean the app was fast or idle. Hours are kept for 7 days. For the state of the database itself, use database_health.
  DESC

  input_schema(
    properties: {
      period: { type: "string", enum: PERIODS.keys, description: "Defaults to day." },
      at: { type: "string", description: "ISO 8601 date or time inside the wanted period, such as 2026-12-28. Defaults to the latest finished period." },
      sort: { type: "string", enum: SORTS.keys, description: "total_time (default) puts what costs the server most first; p95 puts the slowest first, however rarely it runs." },
      route: { type: "string", description: "Part of a route's path or controller action, such as projects#show. Lists only matching routes, and for the first one adds the time per operation type and its queries with the calling files, from the requests stored in detail: all slow ones and a sample of the rest, for 30 days." },
      limit: { type: "integer", minimum: 1, maximum: 50, description: "Rows per list. Defaults to 15." }
    }
  )

  def self.perform(period: "day", at: nil, sort: "total_time", route: nil, limit: 15, **)
    starts_at = RailsPulse::Summary.normalize_period_start(period, at.present? ? Time.zone.iso8601(at) : PERIODS.fetch(period).ago)
    ends_at = RailsPulse::Summary.calculate_period_end(period, starts_at)
    summaries = RailsPulse::Summary.where(period_type: period, period_start: starts_at)
    overall = summaries.overall_requests.first
    ranked = summaries.order(SORTS.fetch(sort) => :desc).limit(limit.to_i.clamp(1, 50))
    answer = { period:, starts_at:, ends_at:, summarized: overall.present?, all_requests: overall && request_timings(overall) }

    if route.present?
      found = matching_routes(route)
      slowest = ranked.for_routes.where(summarizable_id: found.select(:id))
      respond(answer.merge(routes: route_rows(slowest), first_route_detail: detail(slowest.first&.summarizable_id, starts_at..ends_at, slowest.limit_value)))
    else
      respond(answer.merge(routes: route_rows(ranked.for_routes), queries: query_rows(ranked.for_queries)))
    end
  rescue ArgumentError
    MCP::Tool::Response.new([{ type: "text", text: "at must be an ISO 8601 date or time, such as 2026-12-28" }], error: true)
  end

  class << self
    private

    def matching_routes(text)
      table = RailsPulse::Route.arel_table
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(text)}%"
      RailsPulse::Route.where(table[:path].matches(pattern).or(table[:controller_action].matches(pattern)))
    end

    def route_rows(summaries)
      routes = RailsPulse::Route.where(id: summaries.map(&:summarizable_id)).index_by(&:id)
      summaries.filter_map do |summary|
        route = routes[summary.summarizable_id] or next
        { methods: route.http_methods_list, path: route.path, action: route.controller_action, **request_timings(summary) }
      end
    end

    def query_rows(summaries)
      sql = RailsPulse::Query.where(id: summaries.map(&:summarizable_id)).pluck(:id, :normalized_sql).to_h
      summaries.filter_map do |summary|
        { sql: sql[summary.summarizable_id].truncate(500), **timings(summary) } if sql.key?(summary.summarizable_id)
      end
    end

    def request_timings(summary)
      timings(summary).merge(server_errors: summary.error_count)
    end

    def timings(summary)
      {
        count: summary.count, total_ms: summary.total_duration&.round, average_ms: summary.avg_duration&.round(1),
        p95_ms: summary.p95_duration&.round(1), max_ms: summary.max_duration&.round(1)
      }
    end

    # Operations nest (a template's time includes the queries it runs), so the types never add up to the request.
    def detail(route_id, range, limit)
      requests = RailsPulse::Request.where(route_id:, occurred_at: range)
      stored = requests.count
      return { requests_stored: 0 } if stored.zero?

      operations = RailsPulse::Operation.where(request_id: requests.select(:id))
      total = operations.arel_table[:duration].sum
      {
        requests_stored: stored,
        average_ms_per_request_by_type: operations.group(:operation_type).order(total.desc).sum(:duration).transform_values { (it / stored).to_f.round(1) },
        queries: operations.joins(:query).group("rails_pulse_queries.normalized_sql", :codebase_location).order(total.desc).limit(limit)
                           .pluck("rails_pulse_queries.normalized_sql", :codebase_location, operations.arel_table[:id].count, total)
                           .map { |sql, location, count, ms| { sql: sql.truncate(500), called_from: location, runs_per_request: count.fdiv(stored).round(1), ms_per_request: (ms / stored).to_f.round(1) } }
      }
    end
  end
end
