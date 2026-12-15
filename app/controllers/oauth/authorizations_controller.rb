# frozen_string_literal: true

# The consent screen. Doorkeeper validates the request and issues the code; the
# person, their organizations and the connection are ours. Consent is asked
# every time: an earlier token never stands in for it.
class Oauth::AuthorizationsController < Doorkeeper::AuthorizationsController
  # These three run before sign-in, in the reverse of the order written here:
  # availability, the rate limit, then the request itself, so that nobody
  # authenticates for a request that can only fail.
  prepend_before_action :refuse_invalid_request
  rate_limit to: 30, within: 1.minute, by: -> { anonymous_ip }, prepend: true
  include Oauth::Endpoint

  layout "centered"

  before_action :require_sudo
  before_action :require_organizations, only: %i[new create]
  # Chrome applies form-action to redirects after a form submission, including
  # redirects made by the validated callback to another origin.
  content_security_policy(only: %i[new create]) { |policy| policy.form_action nil }
  helper_method :consent

  def new; end

  def create
    if (approval = consent.approve(params[:organization_ids]))
      redirect_to_external approval.redirect_uri
    elsif !consent.available?
      render :unavailable, status: :forbidden
    else
      flash.now[:alert] = t(".choose_organization")
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    redirect_to_external consent.deny.redirect_uri
  end

  private

  # Doorkeeper builds the client's address, which is why this is allowed to leave the site.
  def redirect_to_external(url)
    redirect_to url, allow_other_host: true, status: :see_other
  end

  def consent
    @consent ||= Oauth::Consent.new(user: current_user, pre_auth:)
  end

  # Nothing Doorkeeper validates depends on who is signed in, so the request
  # checked before sign-in is the one every action works from.
  def pre_auth
    client_pre_auth
  end

  # connection_id is a custom token attribute, which Doorkeeper would otherwise
  # copy from the query string onto the grant and every token after it.
  def pre_auth_params
    super.except(*Doorkeeper.config.custom_access_token_attributes)
  end

  # Always a page, never a redirect: anyone can register a redirect URI, and a
  # link to a malformed request must not carry a visitor there. Only Connect
  # and Cancel, pressed by a signed-in person, lead to the app.
  def refuse_invalid_request
    return if refuse_invalid_client?(pre_auth)

    refusal = refusal_of(pre_auth)
    render_error_response(refusal) if refusal
  end

  # Only an MCP-audienced grant and a query-string redirect are supported.
  def refusal_of(authorization)
    if authorization.authorizable?
      return if authorization.resource_indicators.present? && authorization.response_mode == "query"

      authorization.error = authorization.resource_indicators.present? ? Doorkeeper::Errors::UnsupportedResponseMode : Doorkeeper::Errors::InvalidTarget
    end
    authorization.error_response
  end

  def require_organizations
    render :unavailable, status: :forbidden unless consent.available?
  end
end
