# frozen_string_literal: true

# The OAuth server behind AI assistant connections (Doorkeeper's tables, with
# Moneygun's own Connection in between) and the organization switch that lets
# administrators keep assistants out.
class CreateOauthTables < ActiveRecord::Migration[8.1]
  def change
    create_table :oauth_applications do |t|
      t.string :name, limit: 100, null: false
      t.string :uid, null: false
      t.string :secret
      t.string :redirect_uri, limit: 4000, null: false
      t.string :scopes, null: false, default: ""
      t.boolean :confidential, null: false, default: true
      t.datetime :client_id_metadata_materialized_at
      t.timestamps
      t.index :uid, unique: true
    end

    create_table :oauth_connections do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.string :scopes, array: true, null: false, default: []
      t.datetime :authorized_at, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.datetime :last_used_at
      t.datetime :last_successful_at
      t.datetime :last_refused_at
      t.string :last_refusal_code
      t.timestamps
    end

    create_table :oauth_connection_organizations do |t|
      t.references :connection, null: false, index: false, foreign_key: { to_table: :oauth_connections, on_delete: :cascade }
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
      t.index %i[connection_id organization_id], unique: true
    end

    create_table :oauth_access_grants do |t|
      t.references :resource_owner, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.references :connection, foreign_key: { to_table: :oauth_connections, on_delete: :cascade }
      t.references :access_token
      t.string :token, null: false
      t.integer :expires_in, null: false
      t.text :redirect_uri, null: false
      t.string :scopes, null: false, default: ""
      t.string :code_challenge
      t.string :code_challenge_method
      t.text :resource
      t.datetime :created_at, null: false
      t.datetime :revoked_at
      t.index :token, unique: true
    end

    create_table :oauth_access_tokens do |t|
      t.references :resource_owner, foreign_key: { to_table: :users, on_delete: :cascade }
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.references :connection, foreign_key: { to_table: :oauth_connections, on_delete: :cascade }
      t.string :token, null: false
      t.string :refresh_token
      t.string :refresh_token_scopes
      t.integer :expires_in
      t.string :scopes
      t.text :resource
      t.datetime :created_at, null: false
      t.datetime :revoked_at
      t.index :token, unique: true
      t.index :refresh_token, unique: true
    end

    add_column :organizations, :assistants_allowed, :boolean, default: true, null: false
  end
end
