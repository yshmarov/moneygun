# frozen_string_literal: true

class Oauth::AccessToken < ApplicationRecord
  include Doorkeeper::Orm::ActiveRecord::Mixins::AccessToken

  belongs_to :connection, class_name: "Oauth::Connection", optional: true

  # The table has no previous_refresh_token column on purpose: with one,
  # Doorkeeper keeps the old refresh token valid until the new access token is
  # first used, and a replay could not be told from a retry.
  #
  # A refresh token that comes back after rotation was copied somewhere, so the
  # whole connection is suspect, not only this link of its chain.
  def refreshable?
    return connection&.usable? unless revoked?

    connection&.revoke!
    false
  end
end
