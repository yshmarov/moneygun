# frozen_string_literal: true

require "test_helper"

class Scim::UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @connection = @organization.create_scim_connection!
    @token = @connection.token
  end

  test "rejects missing credentials" do
    get "/scim/v2/Users", headers: headers(nil)
    assert_response :unauthorized
  end

  test "token scopes listings to its organization" do
    get "/scim/v2/Users", headers: headers(@token)

    assert_response :success
    ids = JSON.parse(response.body)["Resources"].map { |resource| resource["id"].to_i } # rubocop:disable Rails/ResponseParsedBody
    assert_equal @organization.memberships.pluck(:id).sort, ids.sort
  end

  test "provisions a new passwordless member without a throwaway organization" do
    assert_difference -> { User.count } => 1, -> { @organization.memberships.count } => 1,
                      -> { Organization.count } => 0 do
      post "/scim/v2/Users", params: payload("new@acme.example").to_json, headers: headers(@token)
    end

    assert_response :created
    membership = @organization.memberships.joins(:user).find_by!(users: { email: "new@acme.example" })
    assert_equal "scim", membership.provisioned_via
  end

  test "cannot deprovision the organization owner" do
    owner = @organization.memberships.find_by!(user: @organization.owner)

    delete "/scim/v2/Users/#{owner.id}", headers: headers(@token)

    assert_response :conflict
    assert_predicate owner.reload, :active?
  end

  test "deprovisions an ordinary member without deleting history" do
    member = @organization.memberships.create!(user: users(:two), role: "member")

    assert_no_difference "Membership.count" do
      delete "/scim/v2/Users/#{member.id}", headers: headers(@token)
    end

    assert_response :no_content
    assert_predicate member.reload, :deactivated?
  end

  test "provisioning a previously-deprovisioned member reactivates them at the default role" do
    member = @organization.memberships.create!(user: users(:two), role: "admin", deactivated_at: 1.day.ago)

    assert_no_difference -> { @organization.memberships.count } do
      post "/scim/v2/Users", params: payload(users(:two).email).to_json, headers: headers(@token)
    end

    assert_response :created
    assert_predicate member.reload, :active?
    assert_equal "member", member.role
  end

  test "PATCH active true reactivates at the default role" do
    member = @organization.memberships.create!(user: users(:two), role: "admin", deactivated_at: 1.day.ago)

    patch "/scim/v2/Users/#{member.id}",
          params: { schemas: ["urn:ietf:params:scim:api:messages:2.0:PatchOp"],
                    Operations: [{ op: "Replace", path: "active", value: true }] }.to_json,
          headers: headers(@token)

    assert_response :success
    assert_predicate member.reload, :active?
    assert_equal "member", member.role
  end

  test "provisioning an address in another organization's verified domain is refused" do
    create_sso_connection(organizations(:two), domains: ["acme.test"])

    assert_no_difference ["User.count", "Membership.count", "Invitation.count"] do
      post "/scim/v2/Users", params: payload("employee@acme.test").to_json, headers: headers(@token)
    end

    assert_response :conflict
  end

  test "provisioning an address in a domain this organization has verified still works" do
    create_sso_connection(@organization, domains: ["acme.test"])

    assert_difference "Membership.count", 1 do
      post "/scim/v2/Users", params: payload("employee@acme.test").to_json, headers: headers(@token)
    end

    assert_response :created
  end

  test "the service provider config advertises only the bearer scheme we accept" do
    get "/scim/v2/ServiceProviderConfig", headers: headers(@token)

    assert_response :success
    assert_equal ["oauthbearertoken"], JSON.parse(response.body)["authenticationSchemes"].pluck("type") # rubocop:disable Rails/ResponseParsedBody
  end

  test "Entra ID's capitalised \"False\" deactivates the member" do
    member = @organization.memberships.create!(user: users(:two), role: "member")

    patch "/scim/v2/Users/#{member.id}",
          params: { schemas: ["urn:ietf:params:scim:api:messages:2.0:PatchOp"],
                    Operations: [{ op: "Replace", path: "active", value: "False" }] }.to_json,
          headers: headers(@token)

    assert_response :success
    assert_predicate member.reload, :deactivated?
  end

  test "a full PUT with active false, as Okta sends it, deactivates the member" do
    member = @organization.memberships.create!(user: users(:two), role: "member")

    put "/scim/v2/Users/#{member.id}", params: payload(users(:two).email).merge(active: false).to_json, headers: headers(@token)

    assert_response :success
    assert_predicate member.reload, :deactivated?
  end

  test "a refused full PUT with active false, as Okta sends it, is recorded and the owner is told once" do
    owner = @organization.memberships.find_by!(user: @organization.owner)
    admin = @organization.memberships.create!(user: users(:two), role: "admin")

    assert_enqueued_email_with MembershipMailer, :deactivation_refused,
                               params: { recipient: @organization.owner, organization: @organization, membership: owner, reasons: %w[owner] } do
      assert_difference -> { AuditLog.where(action: "membership.deactivation_refused", actor_kind: "scim", subject: owner).count } => 1 do
        put "/scim/v2/Users/#{owner.id}", params: payload(@organization.owner.email).merge(active: false).to_json, headers: headers(@token)
      end
    end

    assert_response :conflict
    assert_predicate owner.reload, :active?
    assert_equal ["owner"], AuditLog.find_by!(action: "membership.deactivation_refused").metadata["reasons"]

    assert_no_enqueued_emails do
      assert_no_difference -> { AuditLog.where(action: "membership.deactivation_refused").count } do
        delete "/scim/v2/Users/#{owner.id}", headers: headers(@token)
      end
    end

    assert_response :conflict
    assert_predicate admin.reload, :active?
  end

  test "provisioning tells the new member they have access, since no invitation reached them" do
    post "/scim/v2/Users", params: payload("new@acme.example").to_json, headers: headers(@token)

    membership = @organization.memberships.joins(:user).find_by!(users: { email: "new@acme.example" })

    assert_enqueued_email_with MembershipMailer, :provisioned, params: { recipient: membership.user, organization: @organization }
  end

  private

  def headers(token)
    values = { "Content-Type" => "application/scim+json", "Accept" => "application/scim+json" }
    values["Authorization"] = "Bearer #{token}" if token
    values
  end

  def payload(email)
    {
      schemas: ["urn:ietf:params:scim:schemas:core:2.0:User"],
      userName: email,
      emails: [{ value: email, type: "work", primary: true }],
      active: true
    }
  end
end
