# frozen_string_literal: true

class Oauth::TokensController < Doorkeeper::TokensController
  include Oauth::Endpoint
  include Oauth::CrossOrigin

  # A hosted assistant sends every customer's traffic from a few addresses, so
  # the working limit is per app. The client_id is the caller's to choose,
  # which is why the address keeps a ceiling of its own.
  rate_limit to: 60, within: 1.minute, name: "client", except: :preflight, by: -> { "#{anonymous_ip}:#{Digest::SHA256.hexdigest(params[:client_id].to_s)[..15]}" }
  rate_limit to: 600, within: 1.minute, name: "address", except: :preflight, by: -> { anonymous_ip }

  # Two exchanges of one code or one refresh token raced, and this one lost.
  rescue_from Doorkeeper::Errors::InvalidGrantReuse do |error|
    (presented_refresh_token || presented_grant)&.connection&.revoke!
    handle_token_exception(error)
  end

  def create
    if presented_refresh_token
      return refuse(:invalid_grant) unless presented_refresh_token.refreshable?
      return refuse(:invalid_scope) unless requested_scope.nil? || presented_refresh_token.connection.consented?(requested_scope)
    end

    presented_grant.connection&.revoke! if presented_grant&.replayed_by?(params[:code_verifier])
    super
  end

  private

  # The access token and its refresh token are one record, so revoking a live
  # one leaves nothing to refresh with: the connection is over. A token that
  # was already rotated out or expired proves nothing about its holder.
  def revoke_token
    return unless revocable_token.revocable?

    super
    token.connection&.revoke!
  end

  def presented_refresh_token
    return @presented_refresh_token if defined?(@presented_refresh_token)

    @presented_refresh_token = (Oauth::AccessToken.by_refresh_token(params[:refresh_token].to_s) if params[:grant_type] == "refresh_token")
  end

  def presented_grant
    return @presented_grant if defined?(@presented_grant)

    @presented_grant = (Oauth::AccessGrant.by_token(params[:code].to_s) if params[:grant_type] == "authorization_code")
  end

  # Doorkeeper reads either spelling.
  def requested_scope
    params[:scope].presence || params[:scopes].presence
  end

  def refuse(name)
    error = Doorkeeper::OAuth::ErrorResponse.new(name:)
    headers.merge!(error.headers)
    render json: error.body, status: error.status
  end
end
