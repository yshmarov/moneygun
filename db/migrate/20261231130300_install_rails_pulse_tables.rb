# frozen_string_literal: true

class InstallRailsPulseTables < ActiveRecord::Migration[8.1]
  def up
    load Rails.root.join("db/rails_pulse_schema.rb")
    RailsPulse::Schema.call(connection)
  end

  def down
    %i[
      rollups events exception_occurrences exception_groups deployments summaries
      operations job_runs jobs requests queries routes
    ].each do |table|
      drop_table "rails_pulse_#{table}", if_exists: true
    end
  end
end
