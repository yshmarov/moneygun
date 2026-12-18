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

# Every upload is scanned, and none is served until its scan comes back clean.
# A host without ClamAV, such as Laravel Cloud below its Enterprise plan, sets
# CLAMAV_ENABLED=false: uploads are then neither scanned nor held back, and serve
# as they would in an app without a scanner. Unset or any other value keeps
# scanning on.
module UploadScanning
  def self.enabled_in?(environment)
    ActiveModel::Type::Boolean.new.cast(environment["CLAMAV_ENABLED"].presence) != false
  end

  mattr_accessor :enabled, default: enabled_in?(ENV)

  # With scanning off no upload is pending, so each one serves and exports, and
  # none is queued for a scanner that is not there.
  module Off
    def scan_status(blob) = UploadScanning.enabled ? super : nil

    def enqueue_scan(blob) = (super if UploadScanning.enabled)
  end
end

ActiveStorageClamav.singleton_class.prepend(UploadScanning::Off)
