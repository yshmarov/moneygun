# frozen_string_literal: true

# Bearer-token access to the shared resource controllers. A controller opts an
# action in with `allow_api_access :action, scope: "projects:read"`; every other
# action stays unreachable to tokens, and a token never falls back to a browser
# session. Everything between "a token arrived" and "the action runs" lives in
# authenticate_api_request.
module ApiAccess
  extend ActiveSupport::Concern

  # These fail before anything is written, so even an assistant may retry with the
  # same key. A Stripe failure is safe too: checkout reuses an open session it finds.
  REFUSED_BEFORE_WRITING = [
    ActiveRecord::RecordNotFound, ActionController::BadRequest, Integrations::InvalidRequest,
    Pundit::NotAuthorizedError, Stripe::StripeError, Pay::Error
  ].freeze

  included do
    class_attribute :api_actions, default: {}
    prepend_before_action :authenticate_api_request
    around_action :replay_idempotent_request, if: :idempotent_request?
    skip_forgery_protection if: -> { Current.access_token.present? }
    after_action :record_successful_api_request
    rescue_from ActiveRecord::RecordNotFound, with: :api_not_found
    rescue_from ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError, Integrations::InvalidRequest,
                ActiveSupport::MessageVerifier::InvalidSignature, with: :api_bad_request
  end

  class_methods do
    # Each action names the scope a token needs; nil means any valid token (discovery).
    def allow_api_access(action, scope:, via: :get, formats: %i[json])
      methods = via == :get ? %w[GET HEAD] : [via.to_s.upcase]
      self.api_actions = api_actions.merge(action.to_s => { methods:, scope:, formats: })
    end
  end

  private

  def authenticate_api_request
    definition = api_actions[action_name]
    return unless request.authorization.present? || assistant_connection || (definition && request.format.json?)

    no_store
    # The CSP nonce starts a session on every response, and a token request must not get its cookie.
    request.session_options[:skip] = true
    return api_error("temporarily_unavailable", :service_unavailable) if Integrations.paused?
    return api_error("not_found", :not_found) unless definition && api_format.in?(definition[:formats]) && request.request_method.in?(definition[:methods])
    # /mcp limits the caller's address before it runs a tool.
    return api_error("rate_limited", :too_many_requests) unless assistant_connection || api_rate_limit("ip:#{anonymous_ip}", 120)

    access_token = identify_access_token
    if access_token.nil? || (refusal_code = access_token.refusal_code)
      access_token&.record_activity(:refused, code: refusal_code)
      response.set_header("WWW-Authenticate", %(Bearer realm="#{api_realm}"))
      return api_error("invalid_token", :unauthorized)
    end
    Current.access_token = access_token
    Current.user = access_token.try(:user)
    Current.actor_kind = access_token.actor_kind
    return api_error("invalid_request", :bad_request) unless request.query_parameters.values.all?(String)
    return api_error("rate_limited", :too_many_requests) unless api_rate_limit("token:#{access_token.reference}", 60)
    return api_error("agreement_required", :forbidden) if Current.user && !Current.user.terms_accepted?
    return api_insufficient_scope(definition[:scope]) if definition[:scope] && access_token.scopes.exclude?(definition[:scope])

    access_token.record_activity(:used)
  end

  # A malformed JSON body makes params unreadable, and Rails then judges the
  # format by the Accept header, so a .json URL would answer 404, not 400.
  def api_format
    request.path_parameters[:format]&.to_sym || request.format.symbol
  end

  # Where a new kind of credential plugs in: return something that answers like an ApiCredential.
  def identify_access_token
    return assistant_connection if assistant_connection

    token = request.authorization.to_s.match(/\ABearer ([^\s]+)\z/i)&.captures&.first
    [User::AccessToken, Organization::AccessToken].find { token.to_s.start_with?(it::PREFIX) }&.identify(token)
  end

  # The connection /mcp authenticated before running a tool as this request. It
  # arrives in the Rack env, where no client header can put it. An OAuth access
  # token sent here directly is bound to /mcp and stays refused.
  def assistant_connection
    request.env[Mcp::ApiCall::CONNECTION].then { it if it.is_a?(Oauth::Connection) }
  end

  def api_realm
    Rails.application.config_for(:settings).dig(:site, :name)
  end

  # RFC 6750 names the missing scope, so a client (or an OAuth flow) can ask for exactly that.
  def api_insufficient_scope(scope)
    response.set_header("WWW-Authenticate", %(Bearer realm="#{api_realm}", error="insufficient_scope", scope="#{scope}"))
    api_error("insufficient_scope", :forbidden)
  end

  # Array types accept only arrays of strings.
  def api_body(root, types)
    raise Integrations::InvalidRequest unless request.content_mime_type == Mime[:json] && request.query_parameters.except("format").empty?

    body = request.request_parameters
    raise Integrations::InvalidRequest unless body.keys == [root] && body[root].is_a?(Hash) && body[root].present?
    raise Integrations::InvalidRequest unless body[root].all? { |key, value| types.key?(key) && types[key].any? { value.is_a?(it) } && (!value.is_a?(Array) || value.all?(String)) }

    params.expect(root => types.map { |key, allowed| allowed.include?(Array) ? { key => [] } : key }).to_h
  end

  def api_time(value)
    Time.iso8601(value)
  rescue ArgumentError
    raise Integrations::InvalidRequest
  end

  def render_api_list(records, collection: nil, next_url: nil)
    response.set_header("Link", %(<#{next_url}>; rel="next")) if collection&.next_cursor
    render json: { data: records, next_cursor: collection&.next_cursor }
  end

  def idempotent_request?
    Current.access_token && request.post? && request.headers["Idempotency-Key"]
  end

  def replay_idempotent_request
    key = request.headers["Idempotency-Key"]
    return api_error("invalid_request", :bad_request) unless key.match?(/\A[\x21-\x7e]{1,255}\z/)

    digest = Digest::SHA256.hexdigest([request.request_method, request.path, request.raw_post].join("\n"))
    outcome, record = Integrations::IdempotencyKey.claim(credential: Current.access_token.reference, key:, request_digest: digest, reclaim: reclaim_abandoned_idempotency_keys?)
    case outcome
    when :reused then api_error("idempotency_key_reused", :conflict)
    when :in_progress then api_error("idempotency_key_in_progress", :conflict)
    when :replay
      response.set_header("Idempotent-Replayed", "true")
      render json: record.response_body, status: record.response_status
    else
      begin
        yield
        performed? ? record.finish(response.status, response.body) : record.destroy!
      rescue *REFUSED_BEFORE_WRITING
        record.destroy!
        raise
      rescue StandardError
        record.destroy! if release_idempotency_key_after_failure?
        raise
      end
    end
  end

  # Hooks for credentials that must not repeat a side effect they cannot see: an
  # assistant reconciles an uncertain write instead of repeating it. Personal and
  # organization tokens may safely retry.
  def reclaim_abandoned_idempotency_keys? = !Current.assistant_connection?
  def release_idempotency_key_after_failure? = !Current.assistant_connection?

  def api_validation_failed(record)
    api_invalid_fields(*record.errors.attribute_names.map(&:to_s))
  end

  def api_invalid_fields(*fields)
    Current.access_token.record_activity(:refused, code: "validation_failed")
    render json: { error: { code: "validation_failed", fields: } }, status: :unprocessable_content
  end

  def api_rate_limit(key, limit)
    count = Rails.cache.increment("rate-limit:integrations:#{key}", 1, expires_in: 1.minute)
    count.nil? || count <= limit
  end

  def api_error(code, status)
    Current.access_token&.record_activity(:refused, code:) if code.in?(ApiActivity::REFUSAL_CODES)
    response.set_header("Retry-After", "60") if status == :too_many_requests
    response.set_header("Retry-After", Integrations::RETRY_AFTER) if status == :service_unavailable
    render json: { error: { code: } }, status:
  end

  def record_successful_api_request
    Current.access_token&.record_activity(:successful) if response.successful?
  end

  def api_not_found(error)
    raise error unless Current.access_token

    api_error("not_found", :not_found)
  end

  def api_bad_request(error)
    raise error unless Current.access_token

    api_error("invalid_request", :bad_request)
  end

  # Where a client can go next from an organization, so it can navigate without the docs.
  # Later phases add their own entries here (webhooks_url), and OpenAPI's Organization
  # schema lists the same keys.
  def api_organization_links(organization)
    {
      projects_url: organization_project_management_projects_url(organization, format: :json),
      members_url: organization_memberships_url(organization, format: :json),
      invitations_url: organization_invitations_url(organization, format: :json),
      audit_trail_url: organization_audit_logs_url(organization, format: :json),
      billing_url: organization_subscriptions_url(organization, format: :json),
      webhooks_url: organization_webhooks_url(organization, format: :json)
    }
  end

  def audit_metadata_read(records)
    Integrations.audit!("integration.metadata_read", **Current.access_token.audit_reference,
                                                     resource: controller_path, record_ids: Array(records).map(&:to_param))
  end
end
