# frozen_string_literal: true

class AddRequireTwoFactorToOrganizations < ActiveRecord::Migration[8.1]
  def change
    add_column :organizations, :require_two_factor, :boolean, default: false, null: false
  end
end
