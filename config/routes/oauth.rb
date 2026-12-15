# frozen_string_literal: true

use_doorkeeper do
  controllers authorizations: "oauth/authorizations", tokens: "oauth/tokens", metadata: "oauth/metadata"
  skip_controllers :applications, :authorized_applications, :token_info
end

post "oauth/register", to: "oauth/registrations#create", as: :oauth_registration

match "oauth/register", to: "oauth/registrations#preflight", via: :options
match "oauth/token", to: "oauth/tokens#preflight", via: :options
match "oauth/revoke", to: "oauth/tokens#preflight", via: :options
match ".well-known/oauth-authorization-server", to: "oauth/metadata#preflight", via: :options
