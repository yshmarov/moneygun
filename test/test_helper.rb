# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"

if ENV["COVERAGE"] == "true"
  require "simplecov"

  SimpleCov.start "rails" do
    enable_coverage :branch
    skip "/test/"
    skip "/vendor/"
  end
end

require_relative "../config/environment"
require "rails/test_help"
require "factory_bot_rails"
require "mocha/minitest"
require "webmock/minitest"
require "agreements/test_helper"

# The paid Avo add-ons check their licence on every admin page, in tests too, and offer no stub.
avo_licence_hosts = Rails.application.config.x.avo_pro ? %w[clerk-1.avohq.io clerk-2.avohq.io reports.avohq.io] : []
WebMock.disable_net_connect!(allow_localhost: true, allow: avo_licence_hosts)

# Every tool call a test makes checks its result against the output schema the tool publishes.
Mcp::Server::CONFIGURATION.validate_tool_call_results = true

module ActiveSupport
  class TestCase
    include FactoryBot::Syntax::Methods
    include Agreements::TestHelper

    workers = if ENV["TEST_WORKERS"]
                ENV.fetch("TEST_WORKERS").to_i
              elsif RUBY_PLATFORM.match?(/arm64.*darwin/)
                1
              else
                :number_of_processors
              end
    parallelize(workers: workers)

    parallelize_setup do |worker|
      SimpleCov.at_fork.call(worker) if ENV["COVERAGE"] == "true"
    end

    parallelize_teardown do |_worker|
      SimpleCov.result if ENV["COVERAGE"] == "true"
    end

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Tests run without the ClamAV binaries or signature database.
    setup { ActiveStorageClamav.scanner = ActiveStorageClamav::FakeScanner.new }
    teardown { ActiveStorageClamav.scanner = nil }

    def sign_in(user)
      session_record = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
      host! "example.com" if respond_to?(:host!)
      cookies[:session_token] = session_record.token
    end

    def with_env(variables)
      original = ENV.to_h.slice(*variables.keys)
      ENV.update(variables)
      yield
    ensure
      variables.each_key { |name| ENV[name] = original[name] }
    end

    def sign_out(_user = nil)
      cookies[:session_token] = "" if respond_to?(:cookies)
    end

    def enable_two_factor(user)
      user.enable_two_factor!(ROTP::Base32.random)
    end

    # For what only the paid Avo add-ons do. As a class macro, declare it before any other setup.
    def self.requires_avo_pro = setup { requires_avo_pro }

    def requires_avo_pro
      skip "Needs the paid Avo add-ons and a licence key (docs/admin-panel.md)" unless Rails.application.config.x.avo_pro
    end

    def sign_in_as_admin(user = users(:one))
      enable_two_factor(user)
      sign_in(user)
    end

    def authenticate_sudo(user)
      code = user.two_factor_enabled? ? ROTP::TOTP.new(user.otp_secret).now : user.magic_links.create!(purpose: :sudo).code
      post sudo_path, params: { code: code }
    end

    def encrypt_cookie_value(name, value)
      jar = ActionDispatch::Request.new(Rails.application.env_config.deep_dup).cookie_jar
      jar.encrypted[name] = value
      jar[name]
    end

    def decrypt_cookie_value(name, value)
      jar = ActionDispatch::Request.new(Rails.application.env_config.deep_dup).cookie_jar
      jar[name] = value
      jar.encrypted[name]
    end

    def create_sso_connection(organization, domains: ["acme.com"], verified: true, **attributes)
      connection = organization.build_sso_connection(**attributes)
      Array(domains).each do |domain|
        connection.sso_domains.build(domain: domain, verified_at: (Time.current if verified))
      end
      connection.save!
      connection
    end
  end
end

module SamlTestCertificate
  def self.pem
    @pem ||= begin
      key = OpenSSL::PKey::RSA.new(2048)
      certificate = OpenSSL::X509::Certificate.new
      certificate.version = 2
      certificate.serial = 1
      certificate.subject = certificate.issuer = OpenSSL::X509::Name.new([["CN", "idp.example.com"]])
      certificate.public_key = key.public_key
      certificate.not_before = Time.current.to_time
      certificate.not_after = 10.years.from_now.to_time
      certificate.sign(key, OpenSSL::Digest.new("SHA256"))
      certificate.to_pem
    end
  end
end
