# frozen_string_literal: true

# In-flight SAML handshake state: the tenant, the AuthnRequest ID the assertion
# must answer, and the page to return to afterwards. It can't ride the Rails
# session (the IdP returns the assertion as a cross-site POST, which browsers
# exclude SameSite=Lax cookies from), so it rides its own short-lived cookie.
module SamlFlowCookie
  NAME = "saml_flow"
  TTL = 10.minutes

  def self.write(request, connection_id:, request_id: nil, return_to: nil)
    cross_site = Rails.env.production? || request.host == "localhost"
    request.cookie_jar.encrypted[NAME] = {
      value: { "connection_id" => connection_id, "request_id" => request_id, "return_to" => return_to },
      httponly: true,
      expires: TTL.from_now,
      same_site: cross_site ? :none : :lax,
      secure: cross_site
    }
  end

  def self.read(request) = request.cookie_jar.encrypted[NAME]

  def self.consume(request)
    read(request).tap { request.cookie_jar.delete(NAME) }
  end
end
