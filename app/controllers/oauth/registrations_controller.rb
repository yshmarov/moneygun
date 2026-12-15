# frozen_string_literal: true

class Oauth::RegistrationsController < ActionController::API
  include Oauth::Endpoint
  include Oauth::CrossOrigin

  MAX_BODY_SIZE = 16.kilobytes

  rate_limit to: 20, within: 1.hour, by: -> { anonymous_ip }, except: :preflight

  def create
    return head :content_too_large if request.content_length.to_i > MAX_BODY_SIZE

    registration = Oauth::Registration.new(metadata)
    response.set_header("Cache-Control", "no-store")
    if registration.save
      render json: registration, status: :created
    else
      render json: { error: registration.error }, status: :bad_request
    end
  end

  private

  def metadata
    JSON.parse(request.raw_post).then { it.is_a?(Hash) ? it : {} }
  rescue JSON::ParserError
    {}
  end
end
