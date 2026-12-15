# frozen_string_literal: true

require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  setup do
    @session = users(:one).sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
  end

  test "connects a signed-in user without counting as activity" do
    cookies[:session_token] = @session.token

    connect

    assert_equal @session, connection.current_session
    assert_nil @session.reload.last_seen_at
  end

  test "rejects a connection with no session" do
    assert_reject_connection { connect }
  end

  test "rejects an unknown token" do
    cookies[:session_token] = "not-a-session"

    assert_reject_connection { connect }
  end

  test "rejects an expired session" do
    cookies[:session_token] = @session.token

    travel Session::IDLE_TIMEOUT + 1.day do
      assert_reject_connection { connect }
    end
  end

  test "rejects the session of a banned account" do
    cookies[:session_token] = @session.token
    users(:one).update!(banned_at: Time.current)

    assert_reject_connection { connect }
  end

  test "ending a session disconnects its sockets" do
    internal_channel = "action_cable/#{@session.to_gid_param}"

    assert_broadcast_on(internal_channel, type: "disconnect", reconnect: true) { users(:one).ban! }
  end
end
