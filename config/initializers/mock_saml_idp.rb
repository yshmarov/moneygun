# frozen_string_literal: true

# Kept on disk so an SSO connection pointed at the mock IdP survives a restart.
MockSamlIdp.keypair_path = Rails.root.join("tmp/mock_saml_idp.pem") if Rails.env.development?
