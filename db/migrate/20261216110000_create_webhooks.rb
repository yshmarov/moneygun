# frozen_string_literal: true

# Outgoing webhooks: the endpoints an organization registers, the events the app
# records, and one delivery (with its attempts) per endpoint and event.
#
# The owner columns are polymorphic in shape. `organization_id` keeps its name so
# a later move to a gem or a second owner type does not need a column rename
# while the previous release is still serving requests.
class CreateWebhooks < ActiveRecord::Migration[8.1]
  def change
    create_table :integration_events do |t|
      t.references :organization, null: false, foreign_key: true
      t.string :owner_type, null: false, default: "Organization"
      t.string :event_type, null: false
      # For events an app raises on a schedule: one row per key, so a job that
      # runs twice cannot announce the same thing twice.
      t.string :deduplication_key
      t.jsonb :data, null: false, default: {}
      t.datetime :dispatched_at
      t.timestamps
      t.index :deduplication_key, unique: true
    end

    create_table :webhook_endpoints do |t|
      t.references :organization, null: false, foreign_key: true
      t.string :owner_type, null: false, default: "Organization"
      t.string :name, limit: 100, null: false
      t.text :url, null: false
      t.text :secret, null: false
      t.string :events, array: true, default: [], null: false
      t.boolean :enabled, null: false, default: true
      t.integer :generation, null: false, default: 1
      t.datetime :failure_started_at
      t.references :failure_alert, foreign_key: { to_table: :noticed_events, on_delete: :nullify }
      t.datetime :failure_alert_enqueued_at
      t.timestamps
    end

    create_table :webhook_deliveries do |t|
      # The unique index below leads with the endpoint, so a plain one would repeat it.
      t.references :webhook_endpoint, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :integration_event, null: false, foreign_key: { on_delete: :cascade }
      t.integer :generation, null: false
      t.string :status, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :next_attempt_at, null: false
      t.datetime :locked_at
      t.datetime :delivered_at
      t.integer :response_code
      t.string :error_code
      t.timestamps
      t.index %i[webhook_endpoint_id integration_event_id], unique: true, name: "webhook_delivery_event"
      t.index %i[status next_attempt_at]
    end

    create_table :webhook_attempts do |t|
      t.references :webhook_delivery, null: false, foreign_key: { on_delete: :cascade }
      t.integer :number, null: false
      t.integer :response_code
      t.string :error_code
      t.timestamps
    end
  end
end
