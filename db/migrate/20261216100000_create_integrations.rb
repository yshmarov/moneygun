# frozen_string_literal: true

# API credentials and the idempotency keys that make POSTs safe to retry.
# Personal and organization tokens live in separate tables because they have
# different owners, so a token ID alone is ambiguous (see ApiCredential#reference).
class CreateIntegrations < ActiveRecord::Migration[8.1]
  def change
    create_table :user_access_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, limit: 100, null: false
      t.string :scopes, array: true, default: [], null: false
      t.string :token_digest, null: false
      t.string :token_last_four, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.datetime :last_used_at
      t.datetime :last_successful_at
      t.datetime :last_refused_at
      t.string :last_refusal_code
      t.timestamps
      t.index :token_digest, unique: true
    end

    create_table :organization_access_tokens do |t|
      t.references :organization, null: false, foreign_key: true
      t.string :name, limit: 100, null: false
      t.string :scopes, array: true, default: [], null: false
      t.string :token_digest, null: false
      t.string :token_last_four, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.datetime :last_used_at
      t.datetime :last_successful_at
      t.datetime :last_refused_at
      t.string :last_refusal_code
      t.timestamps
      t.index :token_digest, unique: true
    end

    create_table :api_idempotency_keys do |t|
      t.string :credential, null: false
      t.string :key, limit: 255, null: false
      t.string :request_digest, null: false
      t.integer :response_status
      t.text :response_body
      t.timestamps
      t.index %i[credential key], unique: true
      t.index :created_at
    end
  end
end
