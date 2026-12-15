# frozen_string_literal: true

module Oauth::Endpoint
  extend ActiveSupport::Concern

  included do
    prepend_before_action { head :service_unavailable, retry_after: Integrations::RETRY_AFTER if Mcp.paused? }
  end

  private

  # Rate-limit keys sit in the cache, which holds no raw addresses.
  def anonymous_ip
    defined?(super) ? super : Digest::SHA256.hexdigest("#{request.remote_ip}-#{Rails.application.secret_key_base.first(16)}")[..15]
  end
end
