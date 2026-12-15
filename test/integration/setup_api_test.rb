# frozen_string_literal: true

require "test_helper"

class SetupApiTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @token = @user.access_tokens.create!(name: "Setup", scopes: User::AccessToken::SCOPES)
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "creation returns the owner membership and links, and is audited as the API" do
    assert_difference ["Organization.count", "Membership.count"] do
      post organizations_path(format: :json), params: { organization: { name: "API organization" } }, headers: @headers, as: :json
    end

    assert_response :created
    body = response.parsed_body
    organization = @user.organizations.find(body.fetch("id"))

    assert_equal %w[audit_trail_url billing_url id invitations_url members_url membership_id name projects_url webhooks_url], body.keys.sort
    assert_equal "API organization", body["name"]
    assert_equal @user, organization.owner
    assert_predicate organization.memberships.find(body["membership_id"]), :admin?
    assert_equal organization_url(organization), response.headers["Location"]
    assert_equal "no-store", response.headers["Cache-Control"]
    log = AuditLog.where(action: "integration.organization_created").sole

    assert_equal "api", log.actor_kind
    assert_equal organization, log.organization
    assert_equal @token.to_param, log.metadata["token_id"]
    assert_predicate @token.reload, :last_successful_at?
  end

  test "read tokens organization tokens missing revoked and expired credentials cannot create" do
    read = @user.access_tokens.create!(name: "Read", scopes: %w[projects:read])
    bound = organizations(:one).access_tokens.create!(name: "Organization key", scopes: Organization::AccessToken::SCOPES)
    sign_in @user
    assert_no_difference "Organization.count" do
      [read.token, bound.token].each do |raw|
        post organizations_path(format: :json), params: { organization: { name: "Denied" } }, headers: { "Authorization" => "Bearer #{raw}" }, as: :json

        assert_response :forbidden
      end
      post organizations_path(format: :json), params: { organization: { name: "Cookie only" } }, as: :json

      assert_response :unauthorized
      @token.revoke!
      post organizations_path(format: :json), params: { organization: { name: "Revoked" } }, headers: @headers, as: :json

      assert_response :unauthorized
    end
  end

  test "creation requires an organization that is not blocked and current user terms" do
    Flipper.enable(:integrations_blocked, organizations(:one))
    assert_no_difference "Organization.count" do
      post organizations_path(format: :json), params: { organization: { name: "Disabled" } }, headers: @headers, as: :json
    end
    assert_response :not_found
    Flipper.disable(:integrations_blocked)
    User.any_instance.stubs(:terms_accepted?).returns(false)
    post organizations_path(format: :json), params: { organization: { name: "Terms" } }, headers: @headers, as: :json

    assert_response :forbidden
    assert_equal "agreement_required", response.parsed_body.dig("error", "code")
  end

  test "name validation errors and mass assignment return controlled errors without creating anything" do
    assert_no_difference ["Organization.count", "Membership.count"] do
      ["", "x" * 101].each do |name|
        post organizations_path(format: :json), params: { organization: { name: } }, headers: @headers, as: :json

        assert_response :unprocessable_content
        assert_equal(["validation_failed", ["name"]], response.parsed_body["error"].values_at("code", "fields"))
      end
      denied = { name: "Denied" }
      [{ owner_id: users(:two).id }, { admin_granted_access: true }, { metadata: {} }, { privacy_setting: "public" }, { logo: "existing-blob" }].each do |extra|
        post organizations_path(format: :json), params: { organization: denied.merge(extra) }, headers: @headers, as: :json

        assert_response :bad_request
      end
    end
  end

  test "only explicit JSON writes are exposed and billing writes need their own scope" do
    sign_in @user
    assert_no_difference "Organization.count" do
      post organizations_path, params: { organization: { name: "HTML" } }, headers: @headers

      assert_response :not_found
      post organizations_path(format: :json), params: { organization: { name: "Form" } }, headers: @headers

      assert_response :bad_request
    end
    setup_only = @user.access_tokens.create!(name: "Setup only", scopes: User::AccessToken::SCOPES - %w[billing:write])
    post organization_subscriptions_checkout_path(organizations(:one), format: :json), params: { subscription: { price_id: "price_x" } },
                                                                                       headers: { "Authorization" => "Bearer #{setup_only.token}" }, as: :json

    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
    patch organization_path(organizations(:one), format: :json), params: { organization: { name: "Denied" } }, headers: @headers, as: :json

    assert_response :not_found
  end

  test "bearer writes work with CSRF protection enabled while cookie-only JSON is refused" do
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    sign_in @user
    assert_no_difference "Organization.count" do
      post organizations_path(format: :json), params: { organization: { name: "No bearer" } }, as: :json
    end
    assert_response :unauthorized
    post organizations_path(format: :json), params: { organization: { name: "Authenticated bearer" } }, headers: @headers, as: :json

    assert_response :created
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  test "expired and banned token owners cannot write" do
    assert_no_difference "Organization.count" do
      travel 91.days do
        post organizations_path(format: :json), params: { organization: { name: "Expired" } }, headers: @headers, as: :json

        assert_response :unauthorized
      end
      @user.ban!
      post organizations_path(format: :json), params: { organization: { name: "Banned" } }, headers: @headers, as: :json

      assert_response :unauthorized
    end
  end

  test "per user creation rate limit applies across distinct setup tokens" do
    OrganizationsController.any_instance.stubs(:api_rate_limit).returns(true)
    OrganizationsController.any_instance.stubs(:api_rate_limit).with("organization-create:user:#{@user.id}", 10).returns(false)
    assert_no_difference "Organization.count" do
      post organizations_path(format: :json), params: { organization: { name: "Limited" } }, headers: @headers, as: :json
    end
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end
end
