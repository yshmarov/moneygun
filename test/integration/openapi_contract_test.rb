# frozen_string_literal: true

require "test_helper"

# public/openapi.json is the published contract. These tests keep it honest: each
# operation declares the scope its action enforces, each published example is
# valid against its own schema, and real responses validate against the document.
class OpenapiContractTest < ActionDispatch::IntegrationTest
  DOCUMENT = JSON.parse(Rails.public_path.join("openapi.json").read).freeze
  CONTRACT = JSONSchemer.openapi(DOCUMENT)

  ERROR_CODES = {
    "400" => %w[invalid_request], "401" => %w[invalid_token],
    "403" => %w[agreement_required forbidden insufficient_scope two_factor_required], "404" => %w[not_found],
    "409" => %w[idempotency_key_reused idempotency_key_in_progress invitation_unavailable already_subscribed no_subscription],
    "422" => %w[validation_failed], "429" => %w[rate_limited], "503" => %w[temporarily_unavailable]
  }.freeze

  setup do
    @organization = organizations(:one)
    @project = projects(:one)
    @token = users(:one).access_tokens.create!(name: "Contract", scopes: User::AccessToken::SCOPES)
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "each operation declares the scope its action requires and the token types that can hold it" do
    DOCUMENT.fetch("paths").each do |path, item|
      item.each do |method, operation|
        route = Rails.application.routes.recognize_path(path.gsub(/\{\w+\}/, "x"), method: method.upcase)
        scope = "#{route[:controller].camelize}Controller".constantize.api_actions.fetch(route[:action]).fetch(:scope)
        expected = [{ "personalToken" => Array(scope) }]
        expected << { "organizationToken" => Array(scope) } if scope.nil? || Organization::AccessToken::SCOPES.include?(scope)

        assert_equal expected, operation.fetch("security"), "#{method.upcase} #{path}"
        assert operation["operationId"].present?, "#{method.upcase} #{path}"
      end
    end
  end

  test "every operation id is unique and every api action is documented" do
    ids = DOCUMENT.fetch("paths").values.flat_map { |item| item.values.pluck("operationId") }

    assert_equal ids.uniq, ids
    documented = DOCUMENT.fetch("paths").flat_map do |path, item|
      item.keys.map do |method|
        route = Rails.application.routes.recognize_path(path.gsub(/\{\w+\}/, "x"), method: method.upcase)
        [route[:controller], route[:action]]
      end
    end
    declared = ApplicationController.descendants.flat_map { |klass| klass.api_actions.keys.map { |action| [klass.controller_path, action] } if klass.api_actions.present? }.compact
    # A phase that adds an endpoint documents it in public/openapi.json.
    assert_empty declared - documented, "API actions missing from public/openapi.json"
  end

  test "published response examples are complete and use the error code for their status" do
    DOCUMENT.fetch("paths").each do |path, item|
      pointer = URI::DEFAULT_PARSER.escape(path.gsub("~", "~0").gsub("/", "~1"))
      item.each do |method, operation|
        operation.fetch("responses").each do |status, definition|
          next unless definition.dig("content", "application/json")

          example = definition.fetch("content").fetch("application/json").fetch("example")
          schema = CONTRACT.ref("#/paths/#{pointer}/#{method}/responses/#{status}/content/application~1json/schema")

          assert_empty schema.validate(example).to_a, "#{method} #{path} #{status}"
          next if status.start_with?("2")

          assert_includes ERROR_CODES.fetch(status), example.dig("error", "code")
        end
        next unless operation["requestBody"]

        example = operation.dig("requestBody", "content", "application/json", "example")
        schema = CONTRACT.ref("#/paths/#{pointer}/#{method}/requestBody/content/application~1json/schema")

        assert_empty schema.validate(example).to_a, "#{method} #{path} request"
      end
    end
  end

  test "the document is valid OpenAPI 3.1 and reads conform" do
    assert_empty CONTRACT.validate.to_a
    get identity_path(format: :json), headers: @headers

    assert_contract_response("/identity.json")
    get organization_projects_path(@organization, format: :json), headers: @headers

    assert_contract_response("/organizations/{organization_id}/projects.json")
    get organization_project_path(@organization, @project, format: :json), headers: @headers

    assert_contract_response("/organizations/{organization_id}/projects/{id}.json")
    get organization_memberships_path(@organization, format: :json), headers: @headers

    assert_contract_response("/organizations/{organization_id}/members.json")
    get organization_subscriptions_path(@organization, format: :json), headers: @headers

    assert_contract_response("/organizations/{organization_id}/subscriptions.json")
  end

  test "project writes follow the published contract" do
    post organization_projects_path(@organization, format: :json), params: { project: { name: "Contract project", status: "planning" } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/projects.json", 201, method: "post")
    project = Project.find(Project.decode_id(response.parsed_body["id"]))
    patch organization_project_path(@organization, project, format: :json), params: { project: { completion_percentage: 40 } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/projects/{id}.json", 200, method: "patch")
    patch organization_project_path(@organization, project, format: :json), params: { project: { name: "" } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/projects/{id}.json", 422, method: "patch")
    delete organization_project_path(@organization, project, format: :json), headers: @headers

    assert_response :no_content
  end

  test "authentication validation authorization and rate limit errors follow the contract" do
    path = "/identity.json"
    get identity_path(format: :json)

    assert_contract_response(path, 401)
    get identity_path(format: :json, limit: "invalid"), headers: @headers

    assert_contract_response(path, 400)
    User.any_instance.stubs(:terms_accepted?).returns(false)
    get identity_path(format: :json), headers: @headers

    assert_contract_response(path, 403)
    User.any_instance.unstub(:terms_accepted?)
    Flipper.enable(:integrations_blocked, @organization)
    get identity_path(format: :json), headers: @headers

    assert_contract_response(path, 404)
    Rails.cache.stubs(:increment).returns(121)
    get identity_path(format: :json), headers: @headers

    assert_contract_response(path, 429)
  end

  test "organization creation and rename follow the published contract" do
    post organizations_path(format: :json), params: { organization: { name: "Contract organization" } }, headers: @headers, as: :json

    assert_contract_response("/organizations.json", 201, method: "post")
    post organizations_path(format: :json), params: { organization: { name: "" } }, headers: @headers, as: :json

    assert_contract_response("/organizations.json", 422, method: "post")
    patch organization_profile_path(@organization, format: :json), params: { organization: { name: "Renamed" } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/profile.json", 200, method: "patch")
    get identity_path(format: :json), headers: @headers

    assert_equal User::AccessToken::SCOPES, response.parsed_body["scopes"]
  end

  test "audit trail, members and invitations follow the published contract" do
    token = @organization.access_tokens.create!(name: "Admin contract", scopes: %w[audit_log:read members:read members:write])
    headers = { "Authorization" => "Bearer #{token.token}" }
    travel_to 2.minutes.from_now do
      get organization_audit_logs_path(@organization, format: :json), headers: headers

      assert_contract_response("/organizations/{organization_id}/audit_logs.json")
    end
    post organization_invitations_path(@organization, format: :json), params: { invitation: { email: "contract@example.test", role: "member" } }, headers:, as: :json

    assert_contract_response("/organizations/{organization_id}/invitations.json", 201, method: "post")
    post organization_invitations_path(@organization, format: :json), params: { invitation: { email: "invalid", role: "member" } }, headers:, as: :json

    assert_contract_response("/organizations/{organization_id}/invitations.json", 422, method: "post")
    get organization_invitations_path(@organization, format: :json), headers: headers

    assert_contract_response("/organizations/{organization_id}/invitations.json")
    invitation = @organization.invitations.find_by!(email: "contract@example.test")
    travel 3.minutes do
      post resend_organization_invitation_path(@organization, Invitation.encode_id(invitation.id), format: :json), headers: headers

      assert_contract_response("/organizations/{organization_id}/invitations/{id}/resend.json", 200, method: "post")
    end
    delete organization_invitation_path(@organization, Invitation.encode_id(invitation.id), format: :json), headers: headers

    assert_response :no_content
  end

  test "invitations addressed to the user follow the published contract" do
    invitation = organizations(:two).invitations.create!(email: users(:one).email, role: "member", invited_by: users(:two))
    get user_invitations_path(format: :json), headers: @headers

    assert_contract_response("/me/invitations.json")
    patch accept_user_invitation_path(Invitation.encode_id(invitation.id), format: :json), headers: @headers

    assert_contract_response("/me/invitations/{id}/accept.json", 200, method: "patch")
    other = organizations(:three).invitations.create!(email: users(:one).email, role: "member", invited_by: users(:three))
    patch decline_user_invitation_path(Invitation.encode_id(other.id), format: :json), headers: @headers

    assert_response :no_content
    patch decline_user_invitation_path(Invitation.encode_id(other.id), format: :json), headers: @headers

    assert_response :not_found
  end

  test "checkout and billing portal links follow the published contract" do
    Integrations::CheckoutLink.stubs(:find).returns(nil)
    StripePrice.stubs(:configured?).returns(true)
    StripePrice.stubs(:all).returns([StripePrice.new(id: "price_month", unit_amount: 6000, currency: "eur", interval: "month", product_id: "prod_1", active: true, nickname: nil)])
    customer = stub(processor_id: "cus_1", subscription: nil, checkout: stub(url: "https://checkout.stripe.com/c/pay/cs_test", expires_at: 1.day.from_now.to_i),
                    billing_portal: stub(url: "https://billing.stripe.com/p/session/test"))
    Organization.any_instance.stubs(:set_payment_processor)
    Organization.any_instance.stubs(:payment_processor).returns(customer)
    Organization.any_instance.stubs(:subscribed?).returns(false)
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_month" } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/subscriptions/checkout.json", 201, method: "post")
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_other" } }, headers: @headers, as: :json

    assert_contract_response("/organizations/{organization_id}/subscriptions/checkout.json", 422, method: "post")
    post organization_subscriptions_billing_portal_path(@organization, format: :json), headers: @headers

    assert_contract_response("/organizations/{organization_id}/subscriptions/billing_portal.json", 201, method: "post")
  end

  private

  def assert_contract_response(path, status = 200, method: "get")
    assert_response status
    pointer = URI::DEFAULT_PARSER.escape(path.gsub("~", "~0").gsub("/", "~1"))
    schema = CONTRACT.ref("#/paths/#{pointer}/#{method}/responses/#{status}/content/application~1json/schema")

    assert_empty schema.validate(response.parsed_body).to_a
  end
end
