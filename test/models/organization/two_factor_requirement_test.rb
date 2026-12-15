# frozen_string_literal: true

require "test_helper"

class Organization::TwoFactorRequirementTest < ActiveSupport::TestCase
  setup do
    @organization = organizations(:one)
    @user = users(:unassociated)
  end

  def sso_session(user, connection)
    user.sessions.create!(authentication: { "method" => "sso", "connection_id" => connection.id, "membership_id" => 0 })
  end

  def configured_connection(organization, enabled: true, domain: "superails.com")
    organization.build_sso_connection(enabled: enabled, idp_entity_id: "https://idp.example.com/#{organization.id}",
                                      idp_sso_url: "https://idp.example.com/sso", idp_cert: SamlTestCertificate.pem).tap do |connection|
      connection.sso_domains.build(domain: domain, verified_at: Time.current)
      connection.save!
    end
  end

  test "anyone satisfies an organization that does not require it" do
    assert @organization.two_factor_satisfied_by?(@user)
  end

  test "once required, only the member's own second factor counts outside single sign-on" do
    @organization.update!(require_two_factor: true)
    session = @user.sessions.create!(authentication: { "method" => "magic_link" })

    assert_not @organization.two_factor_satisfied_by?(@user, session: session)

    enable_two_factor(@user)

    assert @organization.two_factor_satisfied_by?(@user)
  end

  test "single sign-on counts only through this organization's enabled connection" do
    @organization.update!(require_two_factor: true)
    other = configured_connection(organizations(:two), domain: "other-idp.example")
    foreign_session = sso_session(@user, other)

    assert_not @organization.two_factor_satisfied_by?(@user, session: foreign_session), "another organization's provider"

    disabled = configured_connection(@organization, enabled: false)

    assert_not @organization.reload.two_factor_satisfied_by?(@user, session: sso_session(@user, disabled)), "a disabled connection"

    disabled.update!(enabled: true)

    assert @organization.reload.two_factor_satisfied_by?(@user, session: sso_session(@user, disabled))
  end

  test "another person's session never vouches for a user" do
    @organization.update!(require_two_factor: true)
    connection = configured_connection(@organization)

    assert_not @organization.two_factor_satisfied_by?(@user, session: sso_session(users(:two), connection))
  end

  test "the admin offering the requirement needs their own second factor, unless it is already on" do
    assert_not @organization.two_factor_requirement_available_to?(@user)

    enable_two_factor(@user)

    assert @organization.two_factor_requirement_available_to?(@user)
  end

  test "lists active members who still have no second factor" do
    member = @organization.memberships.create!(user: @user, role: "member")

    assert_includes @organization.memberships_without_two_factor, member

    enable_two_factor(@user)

    assert_not_includes @organization.memberships_without_two_factor, member
  end
end
