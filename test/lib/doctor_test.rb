# frozen_string_literal: true

require "test_helper"
require "open3"

class DoctorTest < ActiveSupport::TestCase
  MASTER_KEY = ("ab" * 16).freeze
  SECRETS = %w[KAMAL_REGISTRY_PASSWORD POSTGRES_PASSWORD AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY BACKUP_ENCRYPTION_KEY UPTIME_MONITOR_TOKEN].freeze
  CREDENTIALS = {
    secret_key_base: "hidden-base", smtp: { user_name: "hidden-user", password: "hidden-smtp" },
    stripe: { private_key: "sk_live_hidden", signing_secret: ["whsec_hidden"] }
  }.freeze

  setup do
    @root = Pathname(Dir.mktmpdir)
    write ".kamal/dotenv", Rails.root.join(".kamal/dotenv").read, perm: 0o755
    write ".env", SECRETS.map { "#{it}=hidden-#{it.downcase}\n" }.join
    write "config/master.key", MASTER_KEY
    write_credentials CREDENTIALS
    write "config/environments/production.rb", "config.action_mailer.smtp_settings = { user_name: Rails.application.credentials.dig(:smtp, :user_name) }\n"
    write_settings site: { name: "Acme", email: "help@acme.eu", address: "1 Road, Paris", website_url: "https://acme.eu" }, plans: { acme_pro: {} }
    write "config/deploy.yml", <<~YAML
      service: acme
      image: <%= ENV.fetch("KAMAL_IMAGE", "your-user/acme") %>
      servers: { web: { hosts: [<%= ENV.fetch("KAMAL_HOST", "192.168.0.1") %>] } }
      proxy: { host: app.acme.eu }
      registry: { username: acme }
      env: { clear: { BUCKET_NAME: acme-production } }
    YAML
    write "website/hugo.yaml", { baseURL: "https://acme.eu/", params: { app_url: "https://app.acme.eu" } }.deep_stringify_keys.to_yaml
    write "db/seeds/agreements.rb", "documents: [{ url: \"https://acme.eu/terms\" }]\n"

    @environment = ENV.to_h
    [*SECRETS, "RAILS_MASTER_KEY", "BUNDLE_WITH", "BUNDLE_PACKAGER__DEV", "AVO_LICENSE_KEY"].each { ENV.delete(it) }
    ENV.update("KAMAL_IMAGE" => "acme/acme", "KAMAL_HOST" => "198.51.100.7")
  end

  teardown do
    ENV.replace(@environment)
    @root.rmtree
  end

  test "a configured app has no findings" do
    assert_empty ids
    assert_predicate doctor, :ok?
    assert_equal "Everything is configured.", doctor.to_s
  end

  test "paid admin add-ons without a licence key are found, since they lock admins out" do
    write ".bundle/config", "---\nBUNDLE_WITH: \"avo_pro\"\n"

    assert_equal %w[admin.license_key], ids
    assert_not_predicate doctor, :ok?
  end

  test "one Avo key without the other is found" do
    ENV["BUNDLE_PACKAGER__DEV"] = "hidden-token"

    assert_equal %w[admin.avo_license_key], ids
    assert_no_match "hidden-token", doctor.to_s
    ENV["AVO_LICENSE_KEY"] = "hidden-key"

    assert_empty Doctor.new(root: @root).findings
  end

  test "each placeholder the template ships with is found" do
    name = Doctor::TEMPLATE_NAME
    @root.join("config/credentials.yml.enc").delete
    @root.join(".env").delete
    %w[KAMAL_IMAGE KAMAL_HOST].each { ENV.delete(it) }
    write "config/environments/production.rb", "  # config.action_mailer.smtp_settings = {}\n"
    write_settings site: { name:, email: "hello@superails.com", website_url: "https://example.com" }, plans: { "#{name.downcase}_pro": {} }
    write "db/seeds/agreements.rb", "url: \"https://example.com/terms\"\n"
    write "website/hugo.yaml", { baseURL: "https://example.com/" }.deep_stringify_keys.to_yaml
    write "config/locales/en.yml", "en:\n  hello: Welcome to #{name}\n"
    write "app/models/sso_domain.rb", "TXT_PREFIX = \"#{name.downcase}-verification\"\n"

    assert_not_predicate doctor, :ok?
    assert_equal %w[
      agreements.urls branding.stored_by_customers branding.text credentials.missing deploy.kamal_host deploy.kamal_image email.delivery
      monitoring.uptime_monitor_token secrets.aws_access_key_id secrets.aws_secret_access_key
      secrets.backup_encryption_key secrets.kamal_registry_password secrets.postgres_password settings.email settings.name settings.plans
      settings.website_url website.urls
    ], ids.sort
  end

  test "a deploy value that is only in .env is reported, because Kamal does not read it from there" do
    ENV.delete("KAMAL_HOST")
    write ".env", "#{@root.join('.env').read}KAMAL_HOST=198.51.100.7\n"

    finding = doctor.findings.sole

    assert_equal "deploy.kamal_host", finding.id
    assert_includes finding.fix, "set -a"
  end

  test "credentials it cannot read are a finding, not a crash" do
    [nil, "f" * 32, "short"].each do |key|
      key ? write("config/master.key", key) : @root.join("config/master.key").delete

      assert_equal ["credentials.locked"], ids
    end
  end

  test "production credentials win over the shared ones" do
    write_credentials CREDENTIALS.except(:secret_key_base), path: "config/credentials/production.yml.enc"

    assert_equal ["credentials.secret_key_base"], ids
    assert_equal ["config/credentials/production.yml.enc"], doctor.findings.sole.files
  end

  test "a Stripe key without a webhook secret is required, and no key at all is only recommended" do
    write_credentials CREDENTIALS.merge(stripe: { private_key: "sk_test_hidden", signing_secret: ["whsec_"] })

    assert_equal({ "stripe.signing_secret" => "required", "stripe.test_mode" => "recommended" }, doctor.findings.to_h { [it.id, it.severity] })

    write_credentials CREDENTIALS.merge(stripe: { private_key: "sk_" })

    assert_equal({ "stripe.private_key" => "recommended" }, doctor.findings.to_h { [it.id, it.severity] })
    assert_predicate doctor, :ok?
  end

  test "no secret value appears in the output" do
    write_credentials CREDENTIALS.merge(secret_key_base: "", stripe: { private_key: "sk_test_hidden", signing_secret: [] })
    write ".env", "POSTGRES_PASSWORD=hidden-password\n"

    assert_operator doctor.findings.size, :>, 3
    assert_no_match(/hidden|#{MASTER_KEY}/o, doctor.report.to_json + doctor.to_s)
  end

  test "the command prints JSON, and its exit status says whether something required is missing" do
    output, status = Open3.capture2(Rails.root.join("bin/doctor").to_s, "--json")
    report = JSON.parse(output)

    assert_equal report["ok"], status.success?
    assert_equal report["findings"].size, report["counts"].values.sum
    assert(report["findings"].all? { it.values_at("id", "severity", "title", "detail", "fix").all?(&:present?) })
  end

  private

  def doctor = Doctor.new(root: @root)

  def ids = doctor.findings.map(&:id)

  def write(path, content, perm: 0o644)
    @root.join(path).tap { it.dirname.mkpath }.write(content, perm:)
  end

  # `development` must not count: the doctor judges what production would use.
  def write_settings(shared)
    write "config/settings.yml", { shared:, development: { site: { website_url: "https://example.com" } } }.deep_stringify_keys.to_yaml
  end

  def write_credentials(values, path: "config/credentials.yml.enc")
    @root.join(path).dirname.mkpath
    key_path = @root.join("fixture.key").tap { it.write(MASTER_KEY) }
    ActiveSupport::EncryptedFile.new(content_path: @root.join(path), key_path:, env_key: "", raise_if_missing_key: true).write(values.deep_stringify_keys.to_yaml)
  end
end
