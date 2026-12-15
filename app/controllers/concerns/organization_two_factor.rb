# frozen_string_literal: true

module OrganizationTwoFactor
  RETURN_TO_KEY = :return_to_after_two_factor

  private

  def require_organization_two_factor
    return if Current.user.nil? || Current.organization.nil?
    return if Current.organization.two_factor_satisfied_by?(Current.user, session: Current.session)

    skip_authorization if respond_to?(:skip_authorization, true)
    return head :forbidden if Current.session.nil?

    flash[:alert] = t("organizations.two_factor_required", organization: Current.organization.name)
    if turbo_frame_request?
      render turbo_stream: turbo_stream.redirect_to(new_user_two_factor_path)
    else
      session[RETURN_TO_KEY] = request.fullpath if request.get?
      redirect_to new_user_two_factor_path
    end
  end
end
