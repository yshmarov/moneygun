# frozen_string_literal: true

class Mcp::ResourceMetadataController < ActionController::API
  before_action -> { head :service_unavailable, retry_after: Integrations::RETRY_AFTER }, if: -> { Mcp.paused? }
  include Mcp::Cors

  def show
    expires_in 1.hour, public: true
    render json: Mcp::ResourceMetadata.to_h
  end
end
