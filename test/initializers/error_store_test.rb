# frozen_string_literal: true

require "test_helper"

class ErrorStoreTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @cache }

  test "the tables match what the installed gem reads and writes" do
    assert_predicate SolidErrors, :migrated?
  end

  test "records application errors once, not twice, and skips webhook delivery" do
    assert_difference -> { SolidErrors::Occurrence.count }, 1 do
      report("page failed")
    end

    ErrorStore::PRIVATE_NAMESPACES.each do |namespace|
      assert_no_difference -> { SolidErrors::Error.count } do
        report("https://receiver.example/secret failed", context: { namespace: })
      end
    end
  end

  test "outside production nobody is emailed" do
    assert_no_enqueued_emails { report("page failed") }
  end

  test "a new error is emailed once, without its message, and again when it returns after being resolved" do
    in_production do
      assert_enqueued_emails(1) { 3.times { report("user jane@example.org failed") } }
      error = SolidErrors::Error.find_by!(message: "user jane@example.org failed")
      error.update!(resolved_at: Time.current)
      assert_enqueued_emails(1) { report("user jane@example.org failed") }
      perform_enqueued_jobs
    end

    first, again = ActionMailer::Base.deliveries.last(2)

    assert_equal "[Moneygun] New error: RuntimeError", first.subject
    assert_equal "[Moneygun] RuntimeError happened again", again.subject
    assert_includes first.body.decoded, "/errors/#{SolidErrors::Error.last.id}"
    [first, again].each { assert_not_includes it.to_s, "jane@example.org" }
  end

  test "an error with a different message every time cannot flood the inbox" do
    in_production do
      assert_enqueued_emails(OperatorAlert::HOURLY_LIMIT) do
        (OperatorAlert::HOURLY_LIMIT + 5).times { report("record #{it} failed") }
      end
    end
  end

  test "cleanup deletes errors older than the retention period, resolved or not" do
    report("old")
    travel ErrorStoreCleanupJob::RETENTION + 1.day
    report("recent")

    ErrorStoreCleanupJob.perform_now

    assert_equal ["recent"], SolidErrors::Error.where(message: %w[old recent]).pluck(:message)
  end

  private

  def report(message, **)
    Rails.error.report(RuntimeError.new(message), handled: true, **)
  end

  def in_production(&)
    Rails.stubs(:env).returns(ActiveSupport::EnvironmentInquirer.new("production"))
    yield
  ensure
    Rails.unstub(:env)
  end
end
