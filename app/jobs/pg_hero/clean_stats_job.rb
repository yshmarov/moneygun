# frozen_string_literal: true

module PgHero
  class CleanStatsJob < ApplicationJob
    queue_as :default

    def perform
      PgHero.clean_query_stats if ActiveRecord::Base.connection.data_source_exists?("pghero_query_stats")
      PgHero.clean_space_stats if ActiveRecord::Base.connection.data_source_exists?("pghero_space_stats")
    end
  end
end
