# frozen_string_literal: true

require "test_helper"

class Organizations::SsoDomainsControllerTest < ActionDispatch::IntegrationTest
  test "admin can claim a domain after recent authentication" do
    organizations(:one).create_sso_connection!
    user = users(:one)
    sign_in user
    authenticate_sudo(user)

    assert_difference -> { organizations(:one).sso_connection.sso_domains.count }, 1 do
      post organization_sso_connection_sso_domains_path(organizations(:one)), params: { sso_domain: { domain: "acme.example" } }
    end
  end

  test "verifying says when another organization already holds the domain" do
    create_sso_connection(organizations(:two), domains: ["acme.example"])
    connection = organizations(:one).create_sso_connection!
    domain = connection.sso_domains.create!(domain: "acme.example")
    user = users(:one)
    sign_in user
    authenticate_sudo(user)

    stub_dns(domain.txt_record) do
      post verify_organization_sso_connection_sso_domain_path(organizations(:one), domain)
    end

    assert_not_predicate domain.reload, :verified?
    assert_equal I18n.t("organizations.sso_domains.verify.taken"), flash[:alert]
  end

  test "verifying a domain whose TXT record is missing says it was not found yet" do
    connection = organizations(:one).create_sso_connection!
    domain = connection.sso_domains.create!(domain: "acme.example")
    user = users(:one)
    sign_in user
    authenticate_sudo(user)

    stub_dns("something-else") do
      post verify_organization_sso_connection_sso_domain_path(organizations(:one), domain)
    end

    assert_not_predicate domain.reload, :verified?
    assert_equal I18n.t("organizations.sso_domains.verify.not_found"), flash[:alert]
  end

  test "verifying a domain whose TXT record is published verifies it" do
    connection = organizations(:one).create_sso_connection!
    domain = connection.sso_domains.create!(domain: "acme.example")
    user = users(:one)
    sign_in user
    authenticate_sudo(user)

    stub_dns(domain.txt_record) do
      post verify_organization_sso_connection_sso_domain_path(organizations(:one), domain)
    end

    assert_predicate domain.reload, :verified?
  end

  test "verifying the admin's own domain under enforcement waits for a single sign-on first" do
    user = users(:one)
    connection = create_sso_connection(organizations(:one), domains: ["other.example"], enabled: true, enforced: true,
                                                            idp_entity_id: "https://idp.example/entity", idp_sso_url: "https://idp.example/sso",
                                                            idp_cert: SamlTestCertificate.pem)
    domain = connection.sso_domains.create!(domain: user.email.split("@").last)
    sign_in user
    authenticate_sudo(user)

    stub_dns(domain.txt_record) do
      post verify_organization_sso_connection_sso_domain_path(organizations(:one), domain)
    end

    assert_not_predicate domain.reload, :verified?
    assert_equal I18n.t("activerecord.errors.models.sso_connection.attributes.enforced.sign_in_through_sso_first"), flash[:alert]
  end

  private

  def stub_dns(*strings)
    record = Struct.new(:strings).new(strings)
    dns = Object.new
    dns.define_singleton_method(:getresources) { |*| [record] }
    original = Resolv::DNS.method(:open)
    Resolv::DNS.define_singleton_method(:open) { |*, &block| block.call(dns) }
    yield
  ensure
    Resolv::DNS.define_singleton_method(:open, original)
  end
end
