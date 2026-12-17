# frozen_string_literal: true

require "test_helper"

class RetryUnloadedJobTest < ActiveJob::TestCase
  class RecordJob < ApplicationJob
    def perform(_record) = nil
  end

  # Gem jobs (mail, notifications, file storage) don't inherit from ApplicationJob.
  class GemJob < ActiveJob::Base # rubocop:disable Rails/ApplicationJob
    def perform(_record) = nil
  end

  test "a job whose record can't load because the database dropped is retried" do
    [RecordJob, GemJob].product([ActiveRecord::ConnectionFailed, ActiveRecord::ConnectionNotEstablished]).each do |job, error|
      User.stubs(:find).raises(error)
      job.perform_later(users(:one))

      perform_enqueued_jobs

      assert_enqueued_jobs 1, only: job
      clear_enqueued_jobs
    end
  end

  test "a job fails loudly when the database stays away" do
    User.stubs(:find).raises(ActiveRecord::ConnectionFailed)
    job = RecordJob.new.tap { it.deserialize(RecordJob.new(users(:one)).serialize.merge("executions" => RetryUnloadedJob::ATTEMPTS - 1)) }

    assert_raises(ActiveJob::DeserializationError) { job.perform_now }
    assert_no_enqueued_jobs only: RecordJob
  end

  test "a job whose record was deleted is dropped" do
    User.stubs(:find).raises(ActiveRecord::RecordNotFound)
    RecordJob.perform_later(users(:one))

    perform_enqueued_jobs

    assert_no_enqueued_jobs only: RecordJob
  end
end
