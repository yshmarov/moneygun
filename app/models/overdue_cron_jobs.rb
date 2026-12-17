# frozen_string_literal: true

# Scheduled jobs whose last due run never finished. A job that raises is
# reported; one that stops being scheduled is silent, and the cleanup and
# purge jobs are how the app keeps its data-retention promises.
module OverdueCronJobs
  GRACE = 1.hour

  def self.keys(schedule: Rails.application.config.good_job.cron)
    last_runs = GoodJob::Job.where(cron_key: schedule.keys).where.not(finished_at: nil).group(:cron_key).maximum(:cron_at)

    # No run on record means a job added since its last due time, or a monthly
    # one whose record GoodJob has deleted after 14 days.
    schedule.filter_map do |key, entry|
      last_run = last_runs[key.to_s] or next
      key.to_s if last_run < Fugit::Cron.parse(entry[:cron]).previous_time(GRACE.ago).to_t
    end
  end
end
