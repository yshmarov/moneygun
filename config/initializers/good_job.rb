# frozen_string_literal: true

Rails.application.configure do
  boolean = ActiveModel::Type::Boolean.new

  config.good_job.preserve_job_records = true
  config.good_job.retry_on_unhandled_error = false
  config.good_job.on_thread_error = ->(exception) { Rails.logger.error(exception) }
  config.good_job.execution_mode = ENV.fetch("GOOD_JOB_EXECUTION_MODE", :external).to_sym
  config.good_job.queues = ENV.fetch("GOOD_JOB_QUEUES", "*")
  config.good_job.dequeue_query_sort = :scheduled_at
  config.good_job.max_threads = ENV.fetch("GOOD_JOB_MAX_THREADS", 5).to_i
  config.good_job.poll_interval = ENV.fetch("GOOD_JOB_POLL_INTERVAL", 10).to_i
  config.good_job.shutdown_timeout = ENV.fetch("GOOD_JOB_SHUTDOWN_TIMEOUT", 25).to_i
  config.good_job.enable_cron = boolean.cast(ENV.fetch("GOOD_JOB_ENABLE_CRON", !Rails.env.production?))
  config.good_job.cron_graceful_restart_period = ENV.fetch("GOOD_JOB_CRON_GRACEFUL_RESTART_PERIOD", 60).to_i

  config.good_job.cron = {
    update_disposable_email_domains: { cron: "0 3 1 * *", class: "DisposableEmailDomainListUpdateJob" },
    cleanup_magic_links: { cron: "0 * * * *", class: "MagicLink::CleanupJob" },
    cleanup_saml_requests: { cron: "20 * * * *", class: "SamlAuthRequest::CleanupJob" },
    cleanup_sessions: { cron: "30 3 * * *", class: "Session::CleanupJob" },
    purge_invitations: { cron: "45 2 * * *", class: "Invitation::PurgeJob" },
    uptime_monitor_watch: { cron: "*/10 * * * *", class: "UptimeMonitorWatchJob" },
    # Retries are scheduled for their due time; this only recovers lost jobs.
    dispatch_integrations: { cron: "*/10 * * * *", class: "Integrations::SweepJob" },
    integration_upkeep: { cron: "*/10 * * * *", class: "Integrations::UpkeepJob" },
    purge_unused_oauth_applications: { cron: "50 2 * * *", class: "Oauth::Application::PurgeJob" },
    cleanup_error_store: { cron: "5 3 * * *", class: "ErrorStoreCleanupJob" },
    purge_data_exports: { cron: "15 3 * * *", class: "DataExport::PurgeJob" },
    purge_unattached_blobs: { cron: "45 3 * * *", class: "ActiveStorage::PurgeUnattachedBlobsJob" },
    purge_soft_deleted_organizations: { cron: "30 4 * * *", class: "Organization::PurgeJob" },
    sweep_unscanned_uploads: { cron: "10 * * * *", class: "ActiveStorageClamav::SweepJob" },
    clamav_signature_update: { cron: "0 4 * * *", class: "ActiveStorageClamav::UpdateSignaturesJob" },
    capture_pghero_query_stats: { cron: "*/15 * * * *", class: "PgHero::CaptureQueryStatsJob" },
    capture_pghero_space_stats: { cron: "30 5 * * *", class: "PgHero::CaptureSpaceStatsJob" },
    clean_pghero_stats: { cron: "45 5 * * *", class: "PgHero::CleanStatsJob" },
    rails_pulse_summaries: { cron: "5 * * * *", class: "RailsPulse::SummaryJob" },
    rails_pulse_cleanup: { cron: "15 1 * * *", class: "RailsPulse::CleanupJob" }
  }

  # On a fresh signature volume the daily 4am cron would leave uploads
  # unscannable until it first runs. Seed freshclam at worker boot when the
  # signatures are stale (or absent) so scanning works immediately after deploy.
  # Only the GoodJob CLI does it: a console on the job role must not enqueue it.
  # The executor hands the boot thread's connection back to the pool, which
  # nothing else would do for the life of the process. The delay outlasts
  # Kamal's handover (deploy_timeout), while the previous release's worker
  # still dequeues and would discard a renamed job class.
  config.after_initialize do
    if GoodJob.cli? && boolean.cast(ENV.fetch("GOOD_JOB_ENABLE_CRON", false))
      Rails.application.executor.wrap do
        recently_refreshed = ActiveRecord::Base.connection.select_value(<<~SQL.squish)
          SELECT 1 FROM good_jobs
          WHERE serialized_params->>'job_class' = 'ActiveStorageClamav::UpdateSignaturesJob'
            AND finished_at > NOW() - INTERVAL '24 hours'
            AND error IS NULL
          LIMIT 1
        SQL

        ActiveStorageClamav::UpdateSignaturesJob.set(wait: 2.minutes).perform_later if recently_refreshed.blank?
      end
    end
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[ClamAV] boot-time signature seed skipped: #{e.message}")
  end
end
