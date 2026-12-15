# frozen_string_literal: true

# An organization token can create projects, and no member stands behind it.
class AllowProjectsWithoutMembership < ActiveRecord::Migration[8.1]
  def change
    change_column_null :projects, :membership_id, true
  end
end
