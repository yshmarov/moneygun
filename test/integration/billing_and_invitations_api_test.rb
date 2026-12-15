# frozen_string_literal: true

require "test_helper"

class BillingAndInvitationsApiTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:one)
    @user = users(:one)
    @token = @organization.access_tokens.create!(name: "Billing", scopes: %w[billing:read billing:write])
    @headers = { "Authorization" => "Bearer #{@token.token}" }
  end

  test "a personal token lists, accepts and declines its own invitations" do
    mine = organizations(:two).invitations.create!(email: @user.email, role: "member", invited_by: users(:two))
    declined = organizations(:three).invitations.create!(email: @user.email, role: "member", invited_by: users(:three))
    elsewhere = organizations(:two).invitations.create!(email: "other@example.test", role: "member", invited_by: users(:two))
    token = @user.access_tokens.create!(name: "Invitations", scopes: %w[invitations:respond])
    headers = { "Authorization" => "Bearer #{token.token}" }
    get user_invitations_path(format: :json), headers: headers

    assert_response :success
    assert_equal [mine, declined].map { Invitation.encode_id(it.id) }.sort, response.parsed_body["data"].pluck("id").sort
    assert_not_includes response.body, mine.token
    patch accept_user_invitation_path(Invitation.encode_id(mine.id), format: :json), headers: headers

    assert_response :success
    assert_equal "member", response.parsed_body["role"]
    assert organizations(:two).memberships.exists?(user: @user)
    patch decline_user_invitation_path(Invitation.encode_id(declined.id), format: :json), headers: headers

    assert_response :no_content
    patch accept_user_invitation_path(Invitation.encode_id(elsewhere.id), format: :json), headers: headers

    assert_response :not_found
  end

  test "invitation answers need their own scope and a personal token" do
    invitation = organizations(:two).invitations.create!(email: @user.email, role: "member", invited_by: users(:two))
    other = @user.access_tokens.create!(name: "Other", scopes: %w[projects:read])
    patch accept_user_invitation_path(Invitation.encode_id(invitation.id), format: :json), headers: { "Authorization" => "Bearer #{other.token}" }

    assert_response :forbidden
    get user_invitations_path(format: :json), headers: @headers

    assert_response :forbidden
  end

  test "billing status reads synced records and needs billing:read" do
    get organization_subscriptions_path(@organization, format: :json), headers: @headers

    assert_response :success
    assert_equal %w[access complimentary subscription], response.parsed_body.keys.sort
    none = @organization.access_tokens.create!(name: "None", scopes: %w[projects:read])
    get organization_subscriptions_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{none.token}" }

    assert_response :forbidden
  end

  test "checkout only accepts configured prices, reuses an open link and never creates a second subscription" do
    StripePrice.stubs(:configured?).returns(true)
    StripePrice.stubs(:all).returns([StripePrice.new(id: "price_month", unit_amount: 6000, currency: "eur", interval: "month", product_id: "prod_1", active: true, nickname: nil)])
    session = stub(url: "https://checkout.stripe.com/c/pay/cs_test", expires_at: 1.day.from_now.to_i)
    processor = stub(processor_id: "cus_1", subscription: nil)
    processor.expects(:checkout).once.returns(session)
    Organization.any_instance.stubs(:set_payment_processor)
    Organization.any_instance.stubs(:payment_processor).returns(processor)
    Organization.any_instance.stubs(:subscribed?).returns(false)
    Organization.any_instance.stubs(:trial_eligible?).returns(false)
    Integrations::CheckoutLink.stubs(:find).returns(nil).then.returns(session)
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_other" } }, headers: @headers, as: :json

    assert_response :unprocessable_content
    assert_equal ["price_id"], response.parsed_body.dig("error", "fields")
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_month" } }, headers: @headers, as: :json

    assert_response :created
    assert_equal "https://checkout.stripe.com/c/pay/cs_test", response.parsed_body["url"]
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_month" } }, headers: @headers, as: :json

    assert_response :created
    assert @organization.audit_logs.exists?(action: "integration.billing_checkout_created")
    assert @organization.audit_logs.exists?(action: "integration.billing_checkout_retrieved")
    Organization.any_instance.stubs(:subscribed?).returns(true)
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_month" } }, headers: @headers, as: :json

    assert_response :conflict
    assert_equal "already_subscribed", response.parsed_body.dig("error", "code")
  end

  test "checkout adds tax and asks for a tax ID only when the application collects tax" do
    tax = { automatic_tax: { enabled: true }, tax_id_collection: { enabled: true }, billing_address_collection: "required" }

    assert_equal tax, checkout_options(collect_tax: true).slice(*tax.keys)
    assert_empty checkout_options(collect_tax: false).slice(*tax.keys)
  end

  test "the pricing page says that prices exclude tax only when tax is collected" do
    StripePrice.stubs(:all).returns([])
    StripePrice.stubs(:configured?).returns(true)
    sign_in @user

    { true => 1, false => 0 }.each do |collected, count|
      StripePrice.stubs(:collect_tax?).returns(collected)
      get organization_onboarding_subscription_path(@organization)

      assert_select "p", text: I18n.t("organizations.subscriptions.pricing.excluding_tax"), count: count
    end
  end

  test "billing links are unavailable when payments are not configured, and a portal needs a customer" do
    StripePrice.stubs(:configured?).returns(false)
    post organization_subscriptions_billing_portal_path(@organization, format: :json), headers: @headers

    assert_response :not_found
    StripePrice.stubs(:configured?).returns(true)
    Organization.any_instance.stubs(:payment_processor).returns(stub(processor_id: nil))
    post organization_subscriptions_billing_portal_path(@organization, format: :json), headers: @headers

    assert_response :conflict
    assert_equal "no_subscription", response.parsed_body.dig("error", "code")
  end

  test "billing links need billing:write and an administrator behind a personal token" do
    read = @organization.access_tokens.create!(name: "Read", scopes: %w[billing:read])
    post organization_subscriptions_billing_portal_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{read.token}" }

    assert_response :forbidden
    @organization.memberships.create!(user: users(:unassociated), role: "member")
    personal = users(:unassociated).access_tokens.create!(name: "Member", scopes: %w[billing:write])
    StripePrice.stubs(:configured?).returns(true)
    post organization_subscriptions_billing_portal_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{personal.token}" }

    assert_response :forbidden
  end

  private

  # What Stripe Checkout is asked for.
  def checkout_options(collect_tax:)
    options = nil
    processor = stub(processor_id: "cus_1", subscription: nil)
    processor.stubs(:checkout).with { |**given| options = given }.returns(stub(url: "https://checkout.stripe.com/c/pay/cs_test", expires_at: nil))
    StripePrice.stubs(configured?: true, collect_tax?: collect_tax)
    StripePrice.stubs(:all).returns([StripePrice.new(id: "price_month", unit_amount: 6000, currency: "eur", interval: "month", product_id: "prod_1", active: true, nickname: nil)])
    Integrations::CheckoutLink.stubs(:find).returns(nil)
    Organization.any_instance.stubs(set_payment_processor: nil, payment_processor: processor, subscribed?: false, trial_eligible?: false)
    post organization_subscriptions_checkout_path(@organization, format: :json), params: { subscription: { price_id: "price_month" } }, headers: @headers, as: :json

    assert_response :created
    options
  end
end
