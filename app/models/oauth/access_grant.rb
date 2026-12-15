# frozen_string_literal: true

class Oauth::AccessGrant < ApplicationRecord
  include Doorkeeper::Orm::ActiveRecord::Mixins::AccessGrant

  belongs_to :connection, class_name: "Oauth::Connection", optional: true

  # Asking for the PKCE verifier keeps someone who only saw a used code, in a
  # log or a browser history, from ending another person's connection.
  def replayed_by?(code_verifier)
    revoked? && code_challenge == self.class.generate_code_challenge(code_verifier.to_s)
  end
end
