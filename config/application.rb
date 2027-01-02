# frozen_string_literal: true

require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
# Bundler skips the paid Avo add-ons unless their optional group is installed.
Bundler.require(*Rails.groups, :avo_pro)

module Moneygun
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1
    config.generators.template_engine = :erb

    # Whether the paid Avo add-ons are installed (docs/admin-panel.md).
    config.x.avo_pro = Gem.loaded_specs.key?("avo-mcp_server")
    # Their superclasses come from avo-mcp_server.
    Rails.autoloaders.main.ignore("#{config.root}/app/tools", "#{config.root}/app/policies/avo") unless config.x.avo_pro

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    # components/ is required once by the SimpleForm initializer, which mixes it
    # into the gem's input classes; a reload could never replace it there.
    config.autoload_lib(ignore: %w[assets tasks generators rails_ext components])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
    config.i18n.default_locale = :en
    config.i18n.available_locales = %i[en fr uk pl]
    config.i18n.fallbacks = true
    config.active_record.encryption.support_unencrypted_data = true
    config.active_record.encryption.extend_queries = true
    config.active_support.message_serializer = :json
    config.middleware.delete Rack::Runtime

    # Like the other engines' models, the console audit models stay off ApplicationRecord.
    config.console1984.base_record_class = "::ActiveRecord::Base"
    config.audits1984.base_controller_class = "Admin::ConsoleAudits::BaseController"

    config.to_prepare do
      Noticed::Notification.include Noticed::NotificationExtensions
    end
  end
end
