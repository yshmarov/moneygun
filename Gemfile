# frozen_string_literal: true

# Hijacked releases are usually yanked within days. This also binds Dependabot;
# for an urgent security update run `bundle update GEM --cooldown 0`.
source "https://rubygems.org", cooldown: 3

ruby file: ".ruby-version"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_cable"
gem "msgpack"
gem "good_job"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.3"
gem "ruby-vips", "~> 2.3"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"
  gem "rubocop-rails", require: false
  gem "rubocop-performance", require: false
  gem "rubocop-minitest", require: false
  gem "erb_lint", require: false
  gem "dotenv-rails"
  gem "factory_bot_rails"
  gem "mock_saml_idp", "~> 1.0" # an identity provider to test single sign-on against
  gem "active_record_doctor", github: "gregnavis/active_record_doctor"
end

group :development do
  # Pinned because Bundler skips prereleases; version 6 answers ?pp=agent with a
  # Markdown profile and adds far less overhead. Drop the pin once 6.0.0 is out.
  gem "rack-mini-profiler", "6.0.0.pre4"
  gem "stackprof"
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
  gem "i18n-tasks"
  gem "letter_opener"
  gem "letter_opener_web"
  gem "herb", require: false
  gem "bundler-audit", "~> 0.9", require: false
  gem "lefthook", "~> 2.3", require: false # git hooks, see lefthook.yml
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "axe-core-capybara"
  gem "capybara"
  gem "selenium-webdriver"
  gem "mocha"
  gem "webmock"
  gem "json_schemer", "~> 2.5" # validates the OpenAPI document against real responses
  gem "simplecov", require: false
end

# active record
gem "sqids" # for obfuscating IDs
gem "pagy", "~> 43.8"
gem "ransack", "~> 6.0"
gem "active_storage_validations"
gem "active_storage_authorization"
gem "active_storage_clamav"
gem "active_storage_metadata_stripper"
gem "fx", "~> 0.13.0"
gem "invisible_captcha", "~> 2.3"

# authentication
gem "nondisposable"
gem "rotp", "~> 6.4"
gem "rqrcode", "~> 3.1"
gem "omniauth-saml", "~> 2.2"
gem "omniauth-rails_csrf_protection", "~> 2.0"
gem "scimitar", "~> 2.15"

# authorization
gem "pundit", "~> 2.3"

# frontend
gem "view_component"
gem "active_link_to", "~> 1.1"
gem "rails-i18n"
gem "redcarpet", "~> 3.6"
gem "lexxy", "~> 1.0.4"
gem "simple_form", "~> 5.4"

# admin
gem "allgood", "~> 0.3.0"
gem "avo", "~> 4.5"
# Paid Avo add-ons, off by default: the app installs, boots and deploys without them.
# docs/admin-panel.md says how to turn them on.
group :avo_pro, optional: true do
  source "https://packager.dev/avo-hq/" do
    gem "avo-advanced_search", "~> 4.5"
    gem "avo-authorization", "~> 4.5"
    gem "avo-mcp_server", "~> 4.5"
    gem "avo-menu", "~> 4.5"
  end
end
gem "audits1984", "~> 0.1.7" # where admins read those sessions: /console_audits
gem "console1984", "~> 0.2.6" # records production console sessions
gem "pghero"
gem "rails_pulse", "0.5.1.pre.3" # request and query timings: config/initializers/rails_pulse.rb
gem "solid_errors", "~> 0.12.0" # errors in our own database: config/initializers/solid_errors.rb
# feature flags
gem "flipper-active_record"
gem "flipper-ui"

# payments
gem "pay", "~> 13.9"
gem "stripe", "~> 22.0"

# business logic
gem "refer"
gem "agreements", "~> 1.0"
gem "noticed"

group :production do
  gem "aws-sdk-s3", "~> 1.250", require: false
end

gem "browser", "~> 6.2"
gem "rubyzip"

gem "brakeman", "~> 8.0", group: :development
gem "strong_migrations", "~> 3.0" # Catch unsafe migrations before they hit production
gem "lograge", "~> 0.16.0" # Single-line structured logs for production

# OAuth 2.1 server and MCP endpoint for AI assistants
# Doorkeeper 6.0 final is not released yet; the release candidate carries OAuth 2.1 (PKCE, client ID metadata documents, resource indicators).
gem "doorkeeper", "~> 6.0"
gem "mcp", "~> 1.14"
