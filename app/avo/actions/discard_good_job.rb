# frozen_string_literal: true

class Avo::Actions::DiscardGoodJob < Avo::BaseAction
  self.name = "Discard"
  self.message = "Stop the job(s) from running. Retry brings one back."
  self.confirm_button_label = "Discard"

  def handle(query:, **)
    discarded, skipped = query.partition do |job|
      job.discard_job("Discarded from the admin panel")
      true
    rescue ::GoodJob::Job::ActionForStateMismatchError
      false
    end

    message = "Discarded #{discarded.size} job(s)."
    message += " #{skipped.size} were running or finished." if skipped.any?
    succeed message
  end
end
