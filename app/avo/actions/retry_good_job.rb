# frozen_string_literal: true

class Avo::Actions::RetryGoodJob < Avo::BaseAction
  self.name = "Retry"
  self.message = "Run the discarded job(s) again."
  self.confirm_button_label = "Retry"

  def handle(query:, **)
    retried, skipped = query.partition do |job|
      job.retry_job
      true
    rescue ::GoodJob::Job::ActionForStateMismatchError, ::GoodJob::Job::ActiveJobDeserializationError, ::GoodJob::Job::AdapterNotGoodJobError
      false
    end

    message = "Retried #{retried.size} job(s)."
    message += " #{skipped.size} had not been discarded, or can no longer be loaded." if skipped.any?
    succeed message
  end
end
