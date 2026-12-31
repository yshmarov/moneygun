# frozen_string_literal: true

class IdentifyRunnerSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :console1984_sessions, :runner, :boolean, null: false, default: false
  end
end
