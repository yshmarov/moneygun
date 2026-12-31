# frozen_string_literal: true

class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  # allow_browser versions: :modern

  set_referral_cookie unless: -> { Current.access_token }

  include Pagy::Method
  include CurrentRequest
  include ApiAccess
  include Authentication
  include Authorization
  include Sudo
  include CurrentTimezone
  include Translation
  include UploadParams
  include WwwRedirect
  include Agreements::Enforcement

  rescue_from ActionController::UnknownFormat do
    head :not_acceptable
  end

  # After Authentication, whose callback is what signs the user in for this request.
  # A token request is answered by ApiAccess (agreement_required), never redirected to a browser flow.
  before_action :require_user_terms, if: :browser_user_signed_in?
  before_action :require_onboarding, if: :browser_user_signed_in?

  helper_method :default_authenticated_path, :brand_home_url, :centered_card?, :centered_locale_select?

  private

  def browser_user_signed_in?
    user_signed_in? && Current.access_token.nil?
  end

  # main_app: mounted engines that inherit this controller (Allgood) resolve
  # bare route helpers against their own routes and raise on the app's.
  def default_authenticated_path
    main_app.organizations_path
  end

  def require_user_terms
    require_agreement("user_terms", subject: current_user, location: main_app.user_terms_agreement_path, version: :any)
  end

  # Where the logo leads: into the app, or back to the website for a visitor.
  def brand_home_url
    user_signed_in? ? main_app.root_path : Rails.application.config_for(:settings).dig(:site, :website_url)
  end

  # Centered pages put their content on a card. Override it for a page that brings its own cards.
  def centered_card? = true

  # Signed-in users switch language in the app, which onboarding doesn't show yet.
  def centered_locale_select? = !user_signed_in? || current_user.onboarding_pending?

  def anonymous_ip
    Digest::SHA256.hexdigest("#{request.remote_ip}-#{Rails.application.secret_key_base.first(16)}")[..15]
  end
end
