# frozen_string_literal: true

# What PgHero shows, minus live queries: pg_stat_activity holds the literal SQL another
# connection is running, values included.
class DatabaseHealthTool < Avo::McpServer::Tool
  tool_name "database_health"
  capability "avo:read"

  description <<~DESC
    Report the production database's health, as PgHero shows it: size, the largest tables and indexes, indexes of 1 MB or more that were never scanned, invalid and duplicate indexes, and the slowest normalized queries with their call counts. Use it to investigate slowness or bloat.
  DESC

  input_schema(properties: {})

  def self.perform(**)
    database = PgHero.databases.fetch(:primary)
    health = {
      database_size: database.database_size,
      largest_relations: database.relation_sizes.first(15).map { it.slice(:relation, :type, :size) },
      unused_indexes: database.unused_indexes(max_scans: 0, min_size: 1.megabyte).map { it.slice(:table, :index, :size, :index_scans) },
      invalid_indexes: database.invalid_indexes.map { it.slice(:table, :index) },
      duplicate_indexes: database.duplicate_indexes.map { { unneeded: it[:unneeded_index][:name], covered_by: it[:covering_index][:name] } },
      slowest_queries: slowest_queries(database)
    }
    respond(health)
  end

  def self.slowest_queries(database)
    return "pg_stat_statements is not enabled" unless database.query_stats_enabled?

    database.query_stats(sort: "total_time", limit: 10).map do |stat|
      { query: stat[:query].truncate(500), calls: stat[:calls], total_ms: stat[:total_time].round, average_ms: stat[:average_time].round(1) }
    end
  end
  private_class_method :slowest_queries
end
