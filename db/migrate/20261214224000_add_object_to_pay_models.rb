# frozen_string_literal: true

class AddObjectToPayModels < ActiveRecord::Migration[8.1]
  def change
    add_column :pay_charges, :object, :jsonb
    add_column :pay_customers, :object, :jsonb
    add_column :pay_subscriptions, :object, :jsonb
  end
end
