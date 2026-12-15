# frozen_string_literal: true

# solid_errors ships a schema for a separate database; this is that schema in
# the primary database, so backups and access stay as they are.
class CreateSolidErrors < ActiveRecord::Migration[8.1]
  def change
    create_table :solid_errors do |t|
      t.text :exception_class, null: false
      t.text :message, null: false
      t.text :severity, null: false
      t.text :source
      t.datetime :resolved_at
      t.string :fingerprint, limit: 64, null: false
      t.timestamps
      t.index :fingerprint, unique: true
      t.index :resolved_at
    end

    create_table :solid_errors_occurrences do |t|
      t.references :error, null: false, foreign_key: { to_table: :solid_errors }
      t.text :backtrace
      t.json :context
      t.timestamps
      t.index :created_at
    end
  end
end
