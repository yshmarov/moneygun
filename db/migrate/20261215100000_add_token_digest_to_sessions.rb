# frozen_string_literal: true

class AddTokenDigestToSessions < ActiveRecord::Migration[8.1]
  # One transaction, so a failed step leaves nothing behind to trip a retry.
  # The sessions table is small: the index build holds its write lock for
  # milliseconds. The plaintext column stays, so the previous release keeps
  # serving during deploy. A later migration drops it.
  def up
    safety_assured do
      change_table :sessions, bulk: true do |t|
        t.string :token_digest
        t.change_null :token, true
      end
      execute "UPDATE sessions SET token_digest = encode(sha256(convert_to(token, 'UTF8')), 'hex')"
      add_index :sessions, :token_digest, unique: true
    end
  end

  # Sessions issued after the upgrade have no plaintext token to fall back on.
  def down
    safety_assured do
      execute "DELETE FROM sessions WHERE token IS NULL"
      change_table :sessions, bulk: true do |t|
        t.remove_index :token_digest
        t.remove :token_digest
        t.change_null :token, false
      end
    end
  end
end
