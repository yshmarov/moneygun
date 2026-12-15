# frozen_string_literal: true

class DeletePlaintextMagicLinks < ActiveRecord::Migration[8.1]
  # Codes are now encrypted, and an older plaintext row can't be decrypted.
  # A code lives 15 minutes, so dropping them only means asking for a new one.
  def up
    safety_assured { execute "DELETE FROM magic_links" }
  end

  def down; end
end
