# frozen_string_literal: true

# Walks an assistant app through registration, consent and the token endpoint.
module OauthFlow
  VERIFIER = "verifier-#{'v' * 48}".freeze
  REDIRECT_URI = "https://assistant.example/callback"
  READ = "projects:read members:read"

  def self.included(base)
    base.setup do
      @user = users(:one)
      @organization = organizations(:one)
      # The host sign_in uses, so a request made before it shares its cookies.
      host! "example.com"
    end
  end

  def register(redirect_uris: [REDIRECT_URI], **metadata)
    post oauth_registration_path, params: { client_name: "Assistant", redirect_uris:, **metadata }.to_json,
                                  headers: { "CONTENT_TYPE" => "application/json" }
    response.parsed_body["client_id"]
  end

  def client_id
    @client_id ||= register
  end

  def sign_in_with_sudo(user = @user)
    sign_in user
    authenticate_sudo user
  end

  def authorization_params(**overrides)
    {
      client_id:, redirect_uri: REDIRECT_URI, response_type: "code", scope: READ, state: "state-1",
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false),
      code_challenge_method: "S256", resource: Mcp.resource
    }.merge(overrides).compact
  end

  def approve(organizations: [@organization], **overrides)
    post oauth_authorization_path, params: authorization_params(**overrides).merge(organization_ids: organizations.map(&:to_param))
    redirect_params["code"] if response.redirect?
  end

  def redirect_params
    URI.parse(response.location).then { Rack::Utils.parse_query(it.query || it.fragment) }
  end

  def exchange(code, **overrides)
    post oauth_token_path, params: {
      grant_type: "authorization_code", code:, client_id:, redirect_uri: REDIRECT_URI, code_verifier: VERIFIER, resource: Mcp.resource
    }.merge(overrides).compact
    response.parsed_body
  end

  def refresh(refresh_token, **overrides)
    post oauth_token_path, params: { grant_type: "refresh_token", refresh_token:, client_id: }.merge(overrides)
    response.parsed_body
  end

  def connect(**)
    sign_in_with_sudo
    exchange(approve(**))
  end
end
