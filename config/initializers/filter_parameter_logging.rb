# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += %i[
  passw passcode email secret token _key crypt salt certificate otp ssn cvv cvc SAMLResponse
  invitation_token
]

Rails.application.config.filter_parameters << /\Acode\z/

# A webhook URL often carries the receiver's own key in its path or query.
Rails.application.config.filter_parameters += %w[webhook_endpoint.url webhook.url]

# Searches put whatever was typed, often a name or an email address, in "query", and Avo's in "q".
Rails.application.config.filter_parameters += [/\Aq\z/, /\Aquery\z/]

# Some MCP clients put the end user's location in the request's _meta object.
Rails.application.config.filter_parameters << :_meta
