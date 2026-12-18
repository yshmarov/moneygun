# frozen_string_literal: true

# config/allgood.rb

deployed_revision = lambda do
  ENV["APP_REVISION"].presence || ENV["KAMAL_VERSION"].presence ||
    (Rails.root.join("REVISION").read.strip if Rails.root.join("REVISION").exist?).presence
end

good_job_count = ->(sql) { ActiveRecord::Base.connection.select_value(sql).to_i }
last_cron_success_at = lambda do |job_class|
  ActiveRecord::Base.connection.select_value(<<~SQL.squish)
    SELECT MAX(finished_at) FROM good_jobs
    WHERE serialized_params->>'job_class' = '#{job_class}' AND error IS NULL
  SQL
end

check "We have an active database connection" do
  make_sure ActiveRecord::Base.connection.connect!.active?
end

check "Database can perform a simple query" do
  make_sure ActiveRecord::Base.connection.execute("SELECT 1").any?
end

# Not check_all_pending!: it re-points the process-wide ActiveRecord::Base pool
# at each database in turn, so requests served alongside the health check lost
# their connection or queried the cable database. Ask the pools already connected.
check "Database migrations are up to date" do
  pending = [ActiveRecord::Base, SolidCable::Record].uniq(&:connection_pool).select { it.connection_pool.migration_context.needs_migration? }
  raise Allgood::CheckFailedError, "Pending migrations on #{pending.map { it.connection_pool.db_config.name }.join(', ')}" if pending.any?

  make_sure true, "No pending migrations"
end

check "Disk space usage is below 90%" do
  usage = `df -h / | tail -1 | awk '{print $5}' | sed 's/%//'`.to_i
  expect(usage).to_be_less_than(90)
end

# The image has no `free`, and the container's limit, not the host's RAM, is
# what gets a Puma worker killed. Page cache the kernel can drop doesn't count.
check "Memory usage is below 90%", only: :production do
  stat = File.readlines("/sys/fs/cgroup/memory.stat").to_h { |line| line.split.then { |name, value| [name, value.to_i] } }
  limit = File.read("/sys/fs/cgroup/memory.max").to_i
  raise Allgood::CheckFailedError, "The web container has no memory limit" if limit.zero?

  used = File.read("/sys/fs/cgroup/memory.current").to_i - stat.fetch("inactive_file")
  usage = used * 100 / limit

  make_sure usage < 90, "Using #{usage}% of the container's #{limit / 1.megabyte} MB"
end

check "ClamAV virus scanner is installed", if: -> { UploadScanning.enabled } do
  make_sure system("which", "clamscan", out: File::NULL, err: File::NULL), "clamscan binary not found"
end

check "ClamAV signatures were refreshed in the past 25 hours", only: :production, if: -> { UploadScanning.enabled } do
  refreshed_at = last_cron_success_at.call("ActiveStorageClamav::UpdateSignaturesJob")
  make_sure refreshed_at.present? && refreshed_at.to_time > 25.hours.ago, "ClamAV signatures are stale or missing"
end

check "Cache is accessible and functioning" do
  Rails.cache.write("allgood_test", "ok")
  make_sure Rails.cache.read("allgood_test") == "ok", "The `allgood_test` key in the cache should contain `'ok'`"
end

check "Application revision is available", only: :production do
  make_sure deployed_revision.call.present?, "No deployed revision found"
end

check "GoodJob tables are accessible" do
  make_sure ActiveRecord::Base.connection.data_source_exists?("good_jobs") &&
            ActiveRecord::Base.connection.data_source_exists?("good_job_processes")
end

check "GoodJob has a recent worker heartbeat", only: :production do
  recent = good_job_count.call(<<~SQL.squish)
    SELECT COUNT(*) FROM good_job_processes
    WHERE updated_at > #{ActiveRecord::Base.connection.quote(10.minutes.ago)}
  SQL
  expect(recent).to_be_greater_than(0)
end

check "GoodJob has no failed jobs in the past 24 hours" do
  failures = good_job_count.call(<<~SQL.squish)
    SELECT COUNT(*) FROM good_jobs
    WHERE error IS NOT NULL AND created_at > #{ActiveRecord::Base.connection.quote(24.hours.ago)}
  SQL
  expect(failures).to_eq(0)
end

# A job that raises is reported; one that stops being scheduled is silent.
check "Scheduled jobs ran when they were due", only: :production do
  overdue = OverdueCronJobs.keys
  make_sure overdue.empty?, overdue.empty? ? "No scheduled job is overdue" : "Overdue: #{overdue.join(', ')}"
end

# No `run:` rate limit: with one, Allgood caches a failure for an hour, so a
# single slow response showed as a 60-minute outage. The probe's three round
# trips take about 3s on a normal day, so it gets 5s.
check "Active Storage can write, read, and delete", timeout: 5 do
  key = "allgood/#{SecureRandom.uuid}.txt"
  ActiveStorage::Blob.service.upload(key, StringIO.new("ok"), checksum: Digest::MD5.base64digest("ok"))
  raise Allgood::CheckFailedError, "Active Storage did not return the uploaded probe" unless ActiveStorage::Blob.service.download(key) == "ok"

  ActiveStorage::Blob.service.delete(key)
  key = nil
  make_sure true, "Active Storage probe succeeded"
ensure
  # Cleanup after a timeout runs outside the 5s limit: unbounded, one slow delete
  # held a Puma thread for 50s. A stray 2-byte probe is harmless.
  if key
    begin
      Timeout.timeout(1) { ActiveStorage::Blob.service.delete(key) }
    rescue StandardError
      nil
    end
  end
end

check "Mail delivery is configured", only: :production do
  make_sure ActionMailer::Base.perform_deliveries, "Action Mailer deliveries are disabled"
  make_sure ActionMailer::Base.delivery_method.in?(%i[smtp resend]), "Neither SMTP nor Resend delivery is configured"
end
