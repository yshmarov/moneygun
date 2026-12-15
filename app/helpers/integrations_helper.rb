# frozen_string_literal: true

module IntegrationsHelper
  def api_token_status_badge_class(status)
    { active: "badge-success", expired: "badge-warning", revoked: "badge-error text-error" }.fetch(status)
  end

  # Every scope a token can hold has a plain-language label under integrations.scopes.
  def api_scope_label(scope)
    t("integrations.scopes.#{scope.tr(':', '_')}")
  end
end
