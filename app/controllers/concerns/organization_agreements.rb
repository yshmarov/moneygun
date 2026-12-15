# frozen_string_literal: true

module OrganizationAgreements
  private

  def require_organization_agreement
    return unless Current.organization
    return require_api_organization_agreement if Current.access_token

    redirected = require_agreement(
      "organization_dpa",
      subject: Current.organization,
      location: organization_dpa_agreement_path(Current.organization),
      version: :any
    )
    skip_authorization if redirected && respond_to?(:skip_authorization, true)
  end

  # A token cannot accept an agreement, so it is told to ask a person to.
  def require_api_organization_agreement
    return if Integrations.agreement_accepted?(Current.organization)

    skip_authorization if respond_to?(:skip_authorization, true)
    api_error("agreement_required", :forbidden)
  end
end
