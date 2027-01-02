# frozen_string_literal: true

# https://www.flippercloud.io/docs/get-started/self-hosted
# https://github.com/flippercloud/flipper?tab=readme-ov-file#getting-started
Rails.application.configure do
  ## Memoization ensures that only one adapter call is made per feature per request.
  ## For more info, see https://www.flippercloud.io/docs/optimization#memoization
  # config.flipper.memoize = true

  ## Flipper preloads all features before each request, which is recommended if:
  ##   * you have a limited number of features (< 100?)
  ##   * most of your requests depend on most of your features
  ##   * you have limited gate data combined across all features (< 1k enabled gates, like individual actors, across all features)
  ##
  ## For more info, see https://www.flippercloud.io/docs/optimization#preloading
  # config.flipper.preload = true

  ## Warn or raise an error if an unknown feature is checked
  ## Can be set to `:warn`, `:raise`, or `false`
  # config.flipper.strict = Rails.env.development? && :warn

  ## Show Flipper checks in logs
  # config.flipper.log = true

  ## Reconfigure Flipper to use the Memory adapter and disable Cloud in tests
  # config.flipper.test_help = true

  ## The path that Flipper Cloud will use to sync features
  # config.flipper.cloud_path = "_flipper"

  ## The instrumenter that Flipper will use. Defaults to ActiveSupport::Notifications.
  # config.flipper.instrumenter = ActiveSupport::Notifications
end

Flipper.configure do |config|
  ## Configure other adapters that you want to use here:
  ## See http://flippercloud.io/docs/adapters
  # config.use Flipper::Adapters::ActiveSupportCacheStore, Rails.cache, expires_in: 5.minutes
end

## Register a group that can be used for enabling features.
##
##   Flipper.enable_group :my_feature, :admins
##
## See https://www.flippercloud.io/docs/features#enablement-group
#
# Flipper.register(:admins) do |actor|
#  actor.respond_to?(:admin?) && actor.admin?
# end

# Flipper.configure { |config| config.default { Flipper.new(Flipper::Adapters::ActiveRecord.new) } }
Flipper.register(:users) { |actor| actor.actor.is_a?(User) }
Flipper.register(:organizations) { |actor| actor.actor.is_a?(Organization) }
Flipper::UI.configure do |config|
  config.fun = false
  config.cloud_recommendation = false
  config.show_feature_description_in_list = true
  config.confirm_fully_enable = true
  config.descriptions_source = lambda do |_keys|
    {
      "top_navbar" => "Desktop layout with a top bar for global controls and a sidebar for organization pages only. " \
                      "Enable for a user (User;<id>), an organization (Organization;<id>), or everyone.",
      "search" => "Search across organizations, in the sidebar, the top bar and the mobile bottom bar.",
      "integrations_paused" => "Stops the API, webhooks and assistant connections for everyone while it is on.",
      "integrations_blocked" => "Stops the API, webhooks and assistant connections for one organization (Organization;<id>).",
      "mcp_paused" => "Stops assistant connections for everyone while it is on. The API keeps running."
    }
  end
end
