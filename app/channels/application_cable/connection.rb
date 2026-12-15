# frozen_string_literal: true

module ApplicationCable
  # Live-update sockets belong to a signed-in session. Without a live one, a
  # signed-out or expired browser tab would keep receiving broadcasts.
  class Connection < ActionCable::Connection::Base
    identified_by :current_session

    def connect
      self.current_session = find_live_session
    end

    private

    # Not Session.resume_from_cookie: that counts as activity, and a socket
    # reconnecting in a forgotten tab must not hold the idle timeout open.
    def find_live_session
      session = Session.for_cookie(cookies[:session_token])
      session&.live? ? session : reject_unauthorized_connection
    end
  end
end
