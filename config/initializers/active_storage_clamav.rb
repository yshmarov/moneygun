# frozen_string_literal: true

ActiveStorageClamav.configure do |config|
  config.database_dir = ENV.fetch("CLAMAV_DATABASE_DIR", "/var/lib/clamav")
  config.daemonize = ActiveModel::Type::Boolean.new.cast(ENV.fetch("CLAMAV_DAEMONIZE", false))
  config.config_file = ENV["CLAMAV_CONFIG_FILE"].presence
  config.scan_timeout = ENV.fetch("CLAMAV_SCAN_TIMEOUT", 120).to_i
  config.max_file_size = ENV.fetch("CLAMAV_MAX_FILE_SIZE", "100M")
  config.max_scan_size = ENV.fetch("CLAMAV_MAX_SCAN_SIZE", "200M")
  config.max_files = ENV.fetch("CLAMAV_MAX_FILES", 1_000).to_i
  config.max_recursion = ENV.fetch("CLAMAV_MAX_RECURSION", 10).to_i
end

Rails.application.config.to_prepare do
  # The gem's jobs bypass ApplicationJob's cron reporting.
  [ActiveStorageClamav::SweepJob, ActiveStorageClamav::UpdateSignaturesJob].each { it.include(CronCheckIn) }
end
