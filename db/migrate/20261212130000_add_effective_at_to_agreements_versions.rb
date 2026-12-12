# frozen_string_literal: true

class AddEffectiveAtToAgreementsVersions < ActiveRecord::Migration[8.1]
  def change
    add_column :agreements_versions, :effective_at, :datetime
  end
end
