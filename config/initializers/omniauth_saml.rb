# frozen_string_literal: true

OmniAuth.config.logger = Rails.logger
OmniAuth.config.path_prefix = "/auth"
# Host authorization already refuses forged hosts before this middleware runs;
# repeating its list keeps SAML callback URLs safe if that check is ever loosened.
# Development keeps Rails' default hosts, whose IP ranges and ".localhost"
# wildcard OmniAuth cannot match, so the list is repeated in production only.
OmniAuth.config.allowed_hosts = Rails.application.config.hosts.presence if Rails.env.production?

class SamlRequestTracking < OmniAuth::Strategies::SAML
  def request_phase
    request = ActionDispatch::Request.new(env)
    flow = SamlFlowCookie.read(request)
    connection_id = flow&.dig("connection_id")
    return fail!(:invalid_ticket, ValidationError.new("No SSO connection in progress")) if connection_id.blank?

    SamlAuthRequest.consume(flow["request_id"], sso_connection_id: connection_id)
    authn_request = OneLogin::RubySaml::Authrequest.new
    SamlAuthRequest.start(authn_request.uuid, sso_connection_id: connection_id)
    SamlFlowCookie.write(request, connection_id: connection_id, request_id: authn_request.uuid, return_to: flow["return_to"])

    with_settings { |settings| redirect(authn_request.create(settings, additional_params_for_authn_request)) }
  end

  def callback_phase
    flow = SamlFlowCookie.read(ActionDispatch::Request.new(env))
    request_id = flow&.dig("request_id")
    return fail!(:invalid_ticket, ValidationError.new("SAML response has no matching AuthnRequest")) unless SamlAuthRequest.consume(request_id, sso_connection_id: flow&.dig("connection_id"))

    options[:matches_request_id] = request_id
    super
  end

  # ruby-saml checks our request ID against the Response envelope, which is
  # unsigned, and against the signed assertion only when it names a request.
  # An IdP-initiated assertion names none, so rewrapped it would pass. SAML's
  # Web SSO profile requires a signed answer to name its request; insist on it.
  def handle_response(raw_response, opts, settings)
    super do
      raise ValidationError, "The signed assertion does not answer our AuthnRequest" unless signed_assertion_answers?(options[:matches_request_id])

      yield
    end
  end

  private

  def signed_assertion_answers?(request_id)
    @response_object.send(:xpath_from_signed_assertion, "/a:Subject/a:SubjectConfirmation/a:SubjectConfirmationData")
                    .any? { it.attributes["InResponseTo"] == request_id }
  end
end

SAML_SETUP = lambda do |env|
  request = ActionDispatch::Request.new(env)
  strategy = env["omniauth.strategy"]
  strategy.options[:sp_entity_id] = "#{request.base_url}/auth/saml/metadata"
  strategy.options[:assertion_consumer_service_url] = "#{request.base_url}/auth/saml/callback"

  connection = SsoConnection.enabled.find_by(id: SamlFlowCookie.read(request)&.dig("connection_id"))
  connection&.saml_options(base_url: request.base_url)&.each { |key, value| strategy.options[key] = value }
end

Rails.application.config.middleware.use OmniAuth::Builder do
  provider SamlRequestTracking,
           name: :saml,
           setup: SAML_SETUP,
           slo_enabled: false,
           idp_sso_service_url: "https://sso.invalid/placeholder",
           idp_cert: "",
           name_identifier_format: "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress",
           # The metadata is built from these defaults, not the per-request
           # options, so it must state the signing rule SsoConnection enforces.
           security: { want_assertions_signed: true },
           request_attributes: [
             { name: "email", name_format: "urn:oasis:names:tc:SAML:2.0:attrname-format:basic", friendly_name: "Email address" },
             { name: "name", name_format: "urn:oasis:names:tc:SAML:2.0:attrname-format:basic", friendly_name: "Full name" }
           ]
end
