# frozen_string_literal: true

class Avo::Actions::RunGoodJobNow < Avo::BaseAction
  self.name = "Run now"
  self.message = "Run the scheduled or retrying job(s) now instead of waiting."
  self.confirm_button_label = "Run now"

  def handle(query:, **)
    rescheduled, skipped = query.partition do |job|
      job.reschedule_job
      true
    rescue ::GoodJob::Job::ActionForStateMismatchError
      false
    end

    message = "Moved #{rescheduled.size} job(s) to now."
    message += " #{skipped.size} had already finished." if skipped.any?
    succeed message
  end
end
