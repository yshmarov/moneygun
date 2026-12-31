# frozen_string_literal: true

class Organizations::Onboarding::BaseController < Organizations::BaseController
  layout "centered"
  before_action :authorize_onboarding

  private

  # The person is signed in and onboarded, but these steps have no app bar to switch language from.
  def centered_locale_select? = true

  def authorize_onboarding
    authorize @organization, :edit?
  end
end
