# frozen_string_literal: true

require "active_support"
require "active_support/core_ext"
require "active_support/configuration_file"
require "active_support/encrypted_configuration"
require "json"
require "open3"

# Lists what a new app still has to configure, judged as production would see it.
# Reads files and the environment only: no Rails boot, database or network.
# Findings name settings and never repeat a secret's value.
class Doctor
  # Split so that renaming the app with a search and replace leaves it alone.
  TEMPLATE_NAME = %w[Money gun].join
  TEMPLATE = /#{TEMPLATE_NAME}/i
  EXAMPLE_HOST = %r{(\A|[.@/])example\.(com|org|net)\b}
  EXAMPLE_ADDRESS = /\A(192\.168\.0\.1|203\.0\.113\.\d+)\z/
  SEVERITIES = %w[required recommended optional].freeze

  Finding = Data.define(:id, :severity, :title, :detail, :fix, :files, :docs)

  def initialize(root:)
    @root = Pathname(root)
  end

  def ok? = findings.none? { it.severity == "required" }

  def report
    { ok: ok?, counts: SEVERITIES.index_with { |severity| findings.count { it.severity == severity } }, findings: findings.map(&:to_h) }
  end

  def to_s
    return "Everything is configured." if findings.empty?

    findings.group_by(&:severity).map do |severity, group|
      ["#{severity.capitalize} (#{group.size})", *group.map { describe(it) }].join("\n\n")
    end.join("\n\n")
  end

  def findings
    @findings ||= begin
      @found = []
      check_credentials
      check_email_delivery
      check_stripe
      check_settings
      check_agreements
      check_deployment
      check_deployment_secrets
      check_website
      check_branding
      check_git_remote
      check_admin_panel
      check_optional_services
      @found.sort_by.with_index { |finding, index| [SEVERITIES.index(finding.severity), index] }
    end
  end

  private

  def add(id, severity, title, detail:, fix:, files: [], docs: nil)
    @found << Finding.new(id:, severity:, title:, detail:, fix:, files:, docs:)
  end

  def describe(finding)
    lines = ["  #{finding.title} [#{finding.id}]", finding.detail, "Fix: #{finding.fix}"]
    lines << "Files: #{finding.files.join(', ')}" if finding.files.any?
    lines << "Docs: #{finding.docs}" if finding.docs
    lines.join("\n    ")
  end

  def check_credentials
    if credentials_file.nil?
      add "credentials.missing", "required", "There is no credentials file",
          detail: "Production reads secret_key_base from it, and the Stripe and SMTP keys belong there.",
          fix: "Run `bin/rails credentials:edit`. Commit the .enc file, and keep config/master.key in a password manager.",
          files: ["config/credentials.yml.enc"], docs: "docs/getting-started.md"
    elsif credentials.nil?
      add "credentials.locked", "required", "The credentials cannot be decrypted",
          detail: "RAILS_MASTER_KEY, or config/master.key when it is not set, is missing or belongs to another file. The checks on keys inside the credentials were skipped.",
          fix: "Put the key for #{credentials_file} in config/master.key, or set RAILS_MASTER_KEY in .env.",
          files: [credentials_file], docs: "docs/deployment.md"
    elsif credentials[:secret_key_base].blank?
      add "credentials.secret_key_base", "required", "secret_key_base is missing from the credentials",
          detail: "Production does not start without it, and Active Record encryption derives its keys from it.",
          fix: "Run `bin/rails secret`, then add the result as secret_key_base with `bin/rails credentials:edit`.",
          files: [credentials_file], docs: "docs/getting-started.md"
    end
  end

  # People sign in with an emailed code, so without delivery nobody gets in.
  def check_email_delivery
    active = read("config/environments/production.rb").to_s.lines.grep_v(/\A\s*#/).join
    if active.exclude?("smtp_settings") && !active.match?(/delivery_method\s*=\s*:(?!smtp|test)/)
      add "email.delivery", "required", "Production cannot send email",
          detail: "Sign-in codes go out by email, so nobody can sign in to production.",
          fix: "Uncomment config.action_mailer.smtp_settings, set your provider's address, and add smtp.user_name and smtp.password with `bin/rails credentials:edit`.",
          files: ["config/environments/production.rb"], docs: "docs/getting-started.md"
    elsif credentials && active.include?("credentials.dig(:smtp") && %i[user_name password].any? { credentials.dig(:smtp, it).blank? }
      add "email.credentials", "required", "The SMTP login is missing from the credentials",
          detail: "config/environments/production.rb reads smtp.user_name and smtp.password, and at least one is blank.",
          fix: "Add both with `bin/rails credentials:edit`.", files: [credentials_file], docs: "docs/getting-started.md"
    end
  end

  def check_stripe
    return unless credentials

    key = credentials.dig(:stripe, :private_key).to_s
    if key.delete_prefix("sk_").empty?
      add "stripe.private_key", "recommended", "Stripe is not connected",
          detail: "Billing and the paywalled page stay hidden until there is a key.",
          fix: "Add stripe.private_key and stripe.public_key with `bin/rails credentials:edit`, then run `bin/rails stripe:setup`.",
          files: [credentials_file], docs: "docs/stripe-integration.md"
      return
    end

    if Array(credentials.dig(:stripe, :signing_secret)).all? { it.to_s.delete_prefix("whsec_").empty? }
      add "stripe.signing_secret", "required", "The Stripe webhook has no signing secret",
          detail: "Stripe's webhooks are refused, so a customer can pay without getting a subscription.",
          fix: "Run `HOST=<your app host> bin/rails stripe:setup`. It creates the webhook and prints the secret once. Add it as stripe.signing_secret with `bin/rails credentials:edit`.",
          files: [credentials_file], docs: "docs/stripe-integration.md"
    end
    return unless key.match?(/\A[a-z]+_test_/)

    add "stripe.test_mode", "recommended", "Production would use a Stripe test key",
        detail: "No real card can be charged with it.",
        fix: "Before launch, put the live keys in the credentials production uses and run `bin/rails stripe:setup` with them.",
        files: [credentials_file], docs: "docs/stripe-integration.md"
  end

  def check_settings
    site = settings[:site] || {}
    placeholder_setting "email", "required", "Messages for you go to #{TEMPLATE_NAME}'s author",
                        "Customers see this address, and error alerts are sent to it.", site[:email].to_s.match?(/@superails\.com\z|@example\./)
    placeholder_setting "name", "recommended", "The app is still called #{TEMPLATE_NAME}",
                        "The name appears in the interface, in emails and on invoices.", "#{site[:name]} #{site[:name_html]}".match?(TEMPLATE)
    placeholder_setting "description", "recommended", "The site description is the template's",
                        "Search engines and link previews show it.", site[:description].to_s.include?("SaaS boilerplate for Rails")
    placeholder_setting "address", "recommended", "The business address is the template's",
                        "Every email and receipt shows it.", site[:address].to_s.include?("02-691")
    placeholder_setting "website_url", "recommended", "The website address is an example",
                        "Links from the app to your website lead to example.com.", site[:website_url].to_s.match?(EXAMPLE_HOST)

    keys = (settings[:plans] || {}).keys.grep(TEMPLATE)
    return if keys.empty?

    add "settings.plans", "recommended", "The plans are the template's",
        detail: "#{keys.to_sentence} are placeholder prices. Lookup keys are unique in a Stripe account, so a second app with the same keys cannot share it.",
        fix: "Start each key with your app's name and set your own prices, then run `bin/rails stripe:setup`.",
        files: ["config/settings.yml"], docs: "docs/stripe-integration.md"
  end

  def placeholder_setting(name, severity, title, detail, placeholder)
    return unless placeholder

    add "settings.#{name}", severity, title, detail:, fix: "Set site.#{name} in config/settings.yml.", files: ["config/settings.yml"]
  end

  def check_agreements
    return unless read("db/seeds/agreements.rb").to_s.include?("https://example.")

    add "agreements.urls", "required", "People would accept terms at example.com",
        detail: "Each acceptance is stored as evidence with these links, and a version must not be rewritten afterwards.",
        fix: "Publish your terms, privacy notice and data processing agreement, then put their addresses in the seeds before the first deploy.",
        files: ["db/seeds/agreements.rb"], docs: "docs/agreements.md"
  end

  def check_deployment
    return unless deployment

    deployment_value "KAMAL_HOST", "The server address is a placeholder", Array(deployment.dig(:servers, :web, :hosts)).any?(EXAMPLE_ADDRESS)
    deployment_value "APP_HOST", "The app's public address is an example", deployment.dig(:proxy, :host).to_s.match?(EXAMPLE_HOST)
    deployment_value "KAMAL_IMAGE", "The container image has no owner", deployment[:image].to_s.start_with?("your-user/")
    deployment_value "KAMAL_REGISTRY_USERNAME", "The container registry has no username", deployment.dig(:registry, :username) == "your-user"
    deployment_value "BUCKET_NAME", "The file storage bucket is the template's", deployment.dig(:env, :clear, :BUCKET_NAME).to_s.match?(TEMPLATE)

    return unless deployment[:service].to_s.match?(TEMPLATE)

    add "deploy.service", "recommended", "The deployment is named after the template",
        detail: "Containers, the database and its volume carry this name. Two apps with the same name cannot share a server, and renaming after the first deploy means moving the data.",
        fix: "Before the first deploy, replace the name in these files.",
        files: files_matching(TEMPLATE, "config/deploy.yml", ".kamal/secrets", "bin/*", ".github/workflows/*"), docs: "docs/deployment.md"
  end

  # Kamal 2 does not load .env for config/deploy.yml, so a value only there is ignored.
  def deployment_value(variable, title, placeholder)
    return unless placeholder

    only_in_dotenv = ENV[variable].blank? && read(".env").to_s.match?(/^#{variable}=./)
    add "deploy.#{variable.downcase}", "required", title,
        detail: only_in_dotenv ? "#{variable} is in .env, but Kamal reads config/deploy.yml with exported variables only." : "config/deploy.yml falls back to a placeholder because #{variable} is not exported in this shell.",
        fix: only_in_dotenv ? "Export .env before you deploy: `set -a; . ./.env; set +a`." : "Export #{variable}, or write the value in config/deploy.yml. To deploy from GitHub Actions, set it there too.",
        files: ["config/deploy.yml"], docs: "docs/deployment.md"
  end

  def check_deployment_secrets
    return unless deployment

    {
      "KAMAL_REGISTRY_PASSWORD" => "Kamal cannot push the image without it.",
      "POSTGRES_PASSWORD" => "The production database is created with it.",
      "AWS_ACCESS_KEY_ID" => "Production does not start without file storage.",
      "AWS_SECRET_ACCESS_KEY" => "Production does not start without file storage.",
      "BACKUP_ENCRYPTION_KEY" => "Database backups are encrypted with it."
    }.each do |variable, detail|
      next if deployment_secret(variable).present?

      add "secrets.#{variable.downcase}", "required", "#{variable} is not set",
          detail:,
          fix: "Add it to .env or export it. If you deploy only from GitHub Actions, add it as a secret there; this command cannot see those.",
          files: [".env"], docs: "docs/deployment.md"
    end
  end

  def check_website
    hugo = parse("website/hugo.yaml") || return
    examples = { "baseURL" => hugo[:baseURL], "params.app_url" => hugo.dig(:params, :app_url) }.select { |_, value| value.to_s.match?(EXAMPLE_HOST) }.keys
    return if examples.empty?

    add "website.urls", "recommended", "The marketing website points to example.com",
        detail: "#{examples.to_sentence} #{examples.one? ? 'is a placeholder' : 'are placeholders'}, so its links to the app do not work.",
        fix: "Set baseURL to your website and params.app_url to your app.", files: ["website/hugo.yaml"], docs: "docs/deployment.md"
  end

  def check_branding
    stored = files_matching(/"mg_(pat|oat)_"|(TXT_PREFIX|OTP_ISSUER) = "#{TEMPLATE_NAME}/io, "app/models/**/*.rb")
    if stored.any?
      add "branding.stored_by_customers", "recommended", "Customers would store values that name the template",
          detail: "DNS records for SSO, authenticator app entries and API tokens keep these prefixes. Changing them later breaks domain checks and issued tokens.",
          fix: "Choose your own TXT_PREFIX, OTP_ISSUER and token PREFIX before the first customer.", files: stored
    end

    shown = files_matching(TEMPLATE, "config/locales/**/*.yml", "app/{views,services}/**/*", "app/assets/images/**/*.svg", "website/{content,layouts}/**/*", "website/hugo.yaml", "config/openapi.json", "app.json")
    return if shown.empty?

    add "branding.text", "recommended", "#{TEMPLATE_NAME} is still named in text and images",
        detail: "Visitors, members or API clients can see it.", fix: "Replace it with your app's name, and swap the logo.", files: shown
  end

  def check_git_remote
    origin, = Open3.capture2e("git", "-C", @root.to_s, "remote", "get-url", "origin")
    return unless origin.match?(%r{[:/]yshmarov/#{TEMPLATE_NAME}(\.git)?\s*\z}io)

    add "git.origin", "recommended", "origin is the template's repository",
        detail: "Your own repository should be origin, and the template a second remote to take updates from.",
        fix: "Run `git remote rename origin #{TEMPLATE_NAME.downcase}`, then `git remote add origin <your repository>`.", docs: "docs/getting-started.md"
  end

  # Installed without a key, the paid add-ons answer every admin page with a licence error.
  # Only one of the two keys set means the deployed image gets the free edition.
  def check_admin_panel
    values = %w[BUNDLE_PACKAGER__DEV AVO_LICENSE_KEY].index_with { deployment_secret(it).present? }
    if [*bundler_groups].include?("avo_pro") && !values["AVO_LICENSE_KEY"]
      add "admin.license_key", "required", "The admin panel has no licence key",
          detail: "This machine installs the paid Avo add-ons. Without a key every admin page shows a licence error.",
          fix: "Add AVO_LICENSE_KEY to .env, or run `bundle config unset with` to use the free edition.",
          files: [".env"], docs: "docs/admin-panel.md"
    elsif values.values.one?
      missing = values.key(false)
      add "admin.#{missing.downcase}", "recommended", "The paid admin add-ons are half configured",
          detail: "#{missing} is missing, so a deploy ships the free edition of the admin panel.",
          fix: "Add #{missing} to .env, or remove #{values.key(true)}.", files: [".env"], docs: "docs/admin-panel.md"
    end
  end

  def bundler_groups
    configured = YAML.safe_load(read(".bundle/config").to_s) || {}
    (ENV["BUNDLE_WITH"].presence || configured["BUNDLE_WITH"]).to_s.split(/[:\s]+/)
  end

  def check_optional_services
    return unless deployment

    {
      "UPTIME_MONITOR_TOKEN" => ["The uptime check is off", "/health stays closed, so an outside monitor cannot tell you that the app is down."]
    }.each do |variable, (title, detail)|
      next if deployment_secret(variable).present?

      add "monitoring.#{variable.downcase}", "optional", title, detail:, fix: "Add #{variable} to .env or export it.", files: [".env"], docs: "docs/deployment.md"
    end
  end

  def settings
    @settings ||= (parse("config/settings.yml") || {}).then { (it[:shared] || {}).deep_merge(it[:production] || {}) }
  end

  def deployment
    @deployment ||= parse("config/deploy.yml")
  end

  def credentials_file
    @credentials_file ||= %w[config/credentials/production.yml.enc config/credentials.yml.enc].find { @root.join(it).exist? }
  end

  def credentials
    return @credentials if defined?(@credentials)

    key = deployment_secret("RAILS_MASTER_KEY", "config/master.key").presence
    @credentials = credentials_file && key && decrypt(key)
  end

  def decrypt(key)
    file = ActiveSupport::EncryptedConfiguration.new(config_path: @root.join(credentials_file), key_path: "", env_key: "", raise_if_missing_key: false)
    file.define_singleton_method(:key) { key }
    file.config
  rescue ArgumentError, ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  # Asks the script that .kamal/secrets uses, so both agree on where a value comes from.
  def deployment_secret(name, *fallback)
    value, = Open3.capture2(@root.join(".kamal/dotenv").to_s, name, *fallback, chdir: @root.to_s)
    value.strip
  rescue Errno::ENOENT
    ENV.fetch(name, nil)
  end

  def parse(path)
    ActiveSupport::ConfigurationFile.parse(@root.join(path)).deep_symbolize_keys if @root.join(path).exist?
  end

  def read(path)
    @root.join(path).read if @root.join(path).exist?
  end

  def files_matching(pattern, *globs)
    @root.glob(globs).select { it.file? && it.read.scrub.match?(pattern) }.map { it.relative_path_from(@root).to_s }.sort
  end
end
