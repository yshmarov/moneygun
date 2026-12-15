# frozen_string_literal: true

class Oauth::MetadataController < Doorkeeper::MetadataController
  include Oauth::Endpoint
  include Oauth::CrossOrigin

  self.cross_origin_method = "GET"

  def show
    headers.merge!(metadata_response.headers)
    render json: metadata_response.body.merge(
      registration_endpoint: oauth_registration_url,
      response_modes_supported: %w[query]
    )
  end
end
