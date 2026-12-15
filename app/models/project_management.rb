# frozen_string_literal: true

# The example mini-app: everything Moneygun knows about projects lives under this
# name, and docs/mini-app-pattern.md lists the few places outside it that may
# mention it. Copy its shape for a real module, then remove it.
module ProjectManagement
  # A new table in this module is project_management_<plural>.
  def self.table_name_prefix = "project_management_"

  # Forms and JSON say "project", not "project_management_project".
  def self.use_relative_model_naming? = true
end
