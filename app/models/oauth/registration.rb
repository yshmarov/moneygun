# frozen_string_literal: true

# Dynamic Client Registration (RFC 7591), reduced to what a public client needs.
# Everything else a client sends is ignored and never stored.
class Oauth::Registration
  GRANT_TYPES = %w[authorization_code refresh_token].freeze
  RESPONSE_TYPES = %w[code].freeze

  attr_reader :application, :error

  def initialize(metadata)
    @metadata = metadata
  end

  def save
    @error = "invalid_redirect_uri" unless strings?(redirect_uris)
    @error ||= "invalid_client_metadata" unless public_client?
    return false if error

    @application = Oauth::Application.new(name:, redirect_uri: redirect_uris, confidential: false)
    return true if application.save

    @error = application.errors.include?(:redirect_uri) ? "invalid_redirect_uri" : "invalid_client_metadata"
    false
  end

  def as_json(*)
    {
      client_id: application.uid,
      client_id_issued_at: application.created_at.to_i,
      client_name: application.name,
      redirect_uris: application.redirect_uris,
      grant_types: GRANT_TYPES,
      response_types: RESPONSE_TYPES,
      token_endpoint_auth_method: "none"
    }
  end

  private

  def redirect_uris
    @metadata["redirect_uris"]
  end

  # The name is the app's own claim; without one, where it sends people says most.
  def name
    @metadata["client_name"].presence || URI.parse(redirect_uris.first).host
  rescue URI::InvalidURIError
    nil
  end

  # RFC 7591 §3.2.1 permits substitution; clients must support the returned method.
  def public_client?
    @metadata["client_name"].then { it.nil? || it.is_a?(String) } &&
      @metadata["token_endpoint_auth_method"].then { it.nil? || it.is_a?(String) } &&
      subset?(@metadata["grant_types"], GRANT_TYPES) &&
      subset?(@metadata["response_types"], RESPONSE_TYPES)
  end

  def subset?(values, allowed)
    values.nil? || (strings?(values) && (values - allowed).empty?)
  end

  def strings?(values)
    values.is_a?(Array) && values.present? && values.all?(String)
  end
end
