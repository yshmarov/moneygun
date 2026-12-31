# frozen_string_literal: true

require "test_helper"
require "active_support/testing/isolation"

class AgentRunnerTest < ActiveSupport::TestCase
  include ActiveSupport::Testing::Isolation

  setup do
    @links = MagicLink.where(id: users(:one).magic_links.create!.id)
  end

  test "agents read accounts and metadata, not encrypted attributes" do
    AgentRunner.install!(operator: "Claude Code")

    assert_equal users(:one).email, User.where(id: users(:one).id).pick(:email)
    assert_equal users(:one).id, @links.pick(:user_id)
    assert_raises(AgentRunner::Blocked) { @links.pick(:code) }
    assert_raises(AgentRunner::Blocked) { @links.sole.code }
  end

  test "an agent the wrapper does not know names itself" do
    AgentRunner.install!(operator: "agent:diagnostics")

    assert_raises(AgentRunner::Blocked) { @links.pick(:code) }
  end

  test "people keep normal access" do
    AgentRunner.install!(operator: "operator")

    assert_predicate @links.pick(:code), :present?
  end
end
