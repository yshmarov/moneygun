# frozen_string_literal: true

# Project became ProjectManagement::Project. Its files and rich text name the class they
# belong to, so they follow. Audit entries are append-only and keep the old name;
# AuditLog::RENAMED_SUBJECTS reads them.
class MoveProjectsIntoProjectManagement < ActiveRecord::Migration[8.1]
  TABLES = %w[active_storage_attachments action_text_rich_texts].freeze

  def up = rename("Project", "ProjectManagement::Project")
  def down = rename("ProjectManagement::Project", "Project")

  private

  def rename(from, to)
    TABLES.each do |table|
      safety_assured { execute("UPDATE #{table} SET record_type = #{connection.quote(to)} WHERE record_type = #{connection.quote(from)}") }
    end
  end
end
