# frozen_string_literal: true

# Administrators manage an organization's webhooks. Anything that sends or changes
# what is sent also needs integrations to be on; viewing and removing do not, so a
# paused organization can still see and delete what it has.
class WebhookEndpointPolicy < Organization::BasePolicy
  def create? = super && Integrations.enabled?(membership.organization)
  def update? = create?
  alias rotate? update?
  alias test? update?
  alias retry? update?
end
