# frozen_string_literal: true

# The tools beside Avo, mounted in config/routes/admin.rb and linked from its sidebar.
module Admin::Tools
  LINKS = {
    "Jobs" => "/jobs",
    "Errors" => "/errors",
    "Performance" => "/pulse",
    "Feature flags" => "/feature_flags",
    "Database" => "/pghero",
    "Console audits" => "/console_audits",
    "Health checks" => "/healthcheck"
  }.freeze
end
