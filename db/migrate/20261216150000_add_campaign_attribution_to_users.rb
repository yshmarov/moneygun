# frozen_string_literal: true

class AddCampaignAttributionToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :campaign_attribution, :jsonb, default: {}, null: false
  end
end
