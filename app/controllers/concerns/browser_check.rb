# frozen_string_literal: true

# Refuses a form post that lacks the field shared/_browser_check adds from script. Bots that post the
# HTML without running it never send it; a person whose page did not finish loading gets the form back.
# Declare it before rate limits: a refused post sends nothing, so it must not spend an inbox's allowance.
module BrowserCheck
  extend ActiveSupport::Concern

  class_methods do
    def require_browser_check(**) = before_action(:refuse_without_browser_check, **)
  end

  private

  def refuse_without_browser_check
    return if params[:browser_check] == "1"

    # The user agent tells a real browser from a script when checking for people turned away.
    logger.warn("[Browser check] Refused #{controller_path}##{action_name} user_agent=#{request.user_agent.to_s.first(200).inspect}")
    browser_check_failed
  end
end
