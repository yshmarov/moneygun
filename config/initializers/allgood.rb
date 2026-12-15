# frozen_string_literal: true

# A failed check's message is only on the admin page, which nobody is looking
# at when a short storage failure happens. Write it to the server log so the
# next diagnosis can find it.
Rails.application.config.after_initialize do
  Allgood::HealthcheckController.after_action do
    @results&.reject { it[:success] }&.each do |result|
      Rails.logger.warn("Health check failed: #{result[:name]}: #{result[:message]} (#{result[:duration]} ms)")
    end
  end
end
