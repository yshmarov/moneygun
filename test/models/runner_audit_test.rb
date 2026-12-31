# frozen_string_literal: true

require "test_helper"

class RunnerAuditTest < ActiveSupport::TestCase
  test "encrypts the invocation and keeps its argument boundaries" do
    arguments = ["script.rb", "two words", "a\nb"]
    RunnerAudit.record!(operator: "agent", reason: "Verify script", arguments:)

    session = Console1984::User.find_by!(username: "agent").sessions.sole
    command = session.commands.sole

    assert_predicate session, :runner?
    assert_equal "Verify script", session.reason
    assert_equal arguments.inspect, command.statements
    assert_not_includes command.ciphertext_for(:statements), "script.rb"
  end

  test "a command write failure leaves no empty session" do
    Console1984::Command.any_instance.stubs(:save!).raises(ActiveRecord::RecordInvalid)

    assert_no_difference "Console1984::Session.count" do
      assert_raises(ActiveRecord::RecordInvalid) do
        RunnerAudit.record!(operator: "agent", reason: "Verify failure", arguments: ["1 + 1"])
      end
    end
  end
end
