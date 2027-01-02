# frozen_string_literal: true

# Rails loads the application's classes after the initializers run, and the
# scopes below come from them, so Doorkeeper is configured when they are ready.
Rails.application.config.to_prepare do
  Doorkeeper.configure do
    orm :active_record
    application_class "Oauth::Application"
    access_grant_class "Oauth::AccessGrant"
    access_token_class "Oauth::AccessToken"
    base_controller "ApplicationController"
    realm Rails.application.config_for(:settings).dig(:site, :name)

    resource_owner_authenticator { current_user }

    # OAuth 2.1 for public clients: a code with S256 PKCE, and nothing else.
    grant_flows %w[authorization_code]
    client_authentication :none
    force_pkce
    pkce_code_challenge_methods %w[S256]
    allow_token_introspection false
    access_token_methods :from_bearer_authorization
    allow_http_loopback_redirect_uris true
    # Doorkeeper drops a fetched metadata document's unacceptable redirect URIs
    # one by one; the model would refuse the whole document.
    forbid_redirect_uri { |uri| !Oauth::Application.acceptable_redirect_uri?(uri.to_s) }

    hash_token_secrets
    authorization_code_expires_in 1.minute.to_i
    access_token_expires_in 1.hour.to_i
    use_refresh_token

    # Every scope a personal token can hold, except the ones a connection must
    # not (see Oauth::Connection::SCOPES). All are defaults: assistants make the
    # person sign in again for each scope added later, so the first consent
    # offers every one.
    scopes = Oauth::Connection::SCOPES
    default_scopes(*scopes)

    # An https client_id is the address of the client's own metadata, as Claude
    # and the MCP spec prefer to registration. Anyone may host one, as anyone
    # may register.
    use_client_id_metadata_documents(scopes:)

    issuer Mcp.origin
    resource_indicator_validator ->(resources, _client) { resources == [Mcp.resource] }
    require_resource_indicator true

    # Copied from the grant to every token of its chain. The authorization
    # endpoint must never read it from the request: see Oauth::AuthorizationsController.
    custom_access_token_attributes [:connection_id]
  end
end
