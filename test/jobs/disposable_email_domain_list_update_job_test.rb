# frozen_string_literal: true

require "test_helper"

class DisposableEmailDomainListUpdateJobTest < ActiveJob::TestCase
  test "a failed update raises, so it reaches error tracking" do
    Nondisposable::DomainListUpdater.stubs(:update).returns(false)

    assert_raises(DisposableEmailDomainListUpdateJob::ListError) { DisposableEmailDomainListUpdateJob.perform_now }
  end

  test "an update that starts blocking a member's domain raises and names the domain" do
    Nondisposable::DomainListUpdater.stubs(:update).returns(true)
    Nondisposable::DisposableDomain.stubs(:disposable?).returns(false)
    Nondisposable::DisposableDomain.stubs(:disposable?).with("superails.com").returns(false).then.returns(true)

    error = assert_raises(DisposableEmailDomainListUpdateJob::ListError) { DisposableEmailDomainListUpdateJob.perform_now }
    assert_includes error.message, "superails.com"
  end

  test "a domain blocked before the update is not reported again" do
    Nondisposable::DomainListUpdater.stubs(:update).returns(true)
    Nondisposable::DisposableDomain.stubs(:disposable?).returns(false)
    Nondisposable::DisposableDomain.stubs(:disposable?).with("superails.com").returns(true)

    assert_nothing_raised { DisposableEmailDomainListUpdateJob.perform_now }
  end

  test "is scheduled monthly" do
    entry = Rails.application.config.good_job.cron.values.find { it[:class] == "DisposableEmailDomainListUpdateJob" }

    assert_equal "0 3 1 * *", entry[:cron]
  end
end
