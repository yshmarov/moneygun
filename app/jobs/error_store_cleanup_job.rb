# frozen_string_literal: true

# An error's message and backtrace can hold personal data, so none is kept
# longer than this. solid_errors' own destroy_after removes resolved ones only.
class ErrorStoreCleanupJob < ApplicationJob
  RETENTION = 30.days

  def perform
    SolidErrors::Occurrence.where(created_at: ...RETENTION.ago).delete_all
    SolidErrors::Error.where.missing(:occurrences).delete_all
  end
end
