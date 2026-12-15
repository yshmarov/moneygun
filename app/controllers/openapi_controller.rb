# frozen_string_literal: true

# The published API contract. Not a file in public/: production serves those with
# a one-year cache, and this one changes with the code.
class OpenapiController < ActionController::API
  DOCUMENT = Rails.root.join("config/openapi.json")

  def show
    # The CSP nonce would start a session, and a shared cache must never hold its cookie.
    request.session_options[:skip] = true
    expires_in 5.minutes, public: true
    render json: DOCUMENT.read
  end
end
