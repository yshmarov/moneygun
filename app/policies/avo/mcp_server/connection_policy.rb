# frozen_string_literal: true

# Avo asks `use?` on every MCP call, token exchange and refresh, so a banned or
# demoted admin's live connection stops at once.
class Avo::McpServer::ConnectionPolicy < Admin::ResourcePolicy
  def use? = admin?

  def edit_entitlements? = own?

  def view_log? = own?

  # The model refuses edits and deletes; the grant changes on the Entitlements card and Revoke ends it.
  def edit? = false

  def update? = false

  def destroy? = false

  class Scope < Admin::ResourcePolicy::Scope
    def resolve
      super.where(user:)
    end
  end

  private

  def own?
    admin? && record.try(:user) == user
  end
end
