# frozen_string_literal: true

require "test_helper"

# Runs without the paid Avo add-ons too: there Avo applies no policy, so the controllers must refuse.
class Avo::ReadOnlyRecordsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin
    customer = organizations(:one).set_payment_processor(:fake_processor, allow_fake: true)
    subscription = customer.subscribe(name: "default", plan: "pro")
    error = SolidErrors::Error.create!(exception_class: "RuntimeError", message: "boom", severity: "error", fingerprint: "f" * 64)
    Flipper::Adapters::ActiveRecord::Feature.create!(key: "read_only_flag")
    application = Oauth::Application.create!(name: "Assistant", redirect_uri: "https://assistant.example/callback", confidential: false)

    @records = {
      "sso_connections" => create_sso_connection(organizations(:one)),
      "scim_connections" => ScimConnection.create!(organization: organizations(:one)),
      "webhook_endpoints" => organizations(:one).webhook_endpoints.create!(name: "Hook", url: "https://receiver.example/x", events: %w[project.created]),
      "organization_access_tokens" => organizations(:one).access_tokens.create!(name: "Org", scopes: %w[projects:read]),
      "user_access_tokens" => users(:one).access_tokens.create!(name: "Me", scopes: %w[projects:read]),
      "connected_apps" => Oauth::Connection.authorize!(user: users(:one), application:, scopes: %w[projects:read], organizations: [organizations(:one)]),
      "invitations" => invitations(:pending),
      "pay_customers" => customer,
      "pay_subscriptions" => subscription,
      "pay_charges" => customer.charge(1000),
      "solid_errors" => error,
      "solid_error_occurrences" => error.occurrences.create!(backtrace: "app/models/user.rb:1"),
      "flipper_features" => Flipper::Adapters::ActiveRecord::Feature.find_by!(key: "read_only_flag"),
      "good_jobs" => GoodJob::Job.create!(id: SecureRandom.uuid, job_class: "TestJob", queue_name: "default", active_job_id: SecureRandom.uuid, serialized_params: {})
    }
  end

  test "every read-only resource lists and shows its record" do
    @records.each do |resource, record|
      get "/admin/avo/resources/#{resource}"

      assert_response :success, resource
      get "/admin/avo/resources/#{resource}/#{record.id}"

      assert_response :success, resource
    end
  end

  test "none can be created, edited or deleted" do
    @records.each do |resource, record|
      path = "/admin/avo/resources/#{resource}"

      get "#{path}/new"

      assert_not_equal 200, response.status, "#{resource}: new"
      get "#{path}/#{record.id}/edit"

      assert_not_equal 200, response.status, "#{resource}: edit"
      assert_no_difference(-> { record.class.count }, "#{resource}: create") { post path, params: { resource.singularize => { id: 1 } } }
      patch "#{path}/#{record.id}", params: { resource.singularize => { name: "Changed" } }
      delete "#{path}/#{record.id}"

      assert record.class.exists?(record.id), "#{resource}: delete"
    end
  end

  test "every resource that is not editable is covered here" do
    guarded = Avo::Resources::ResourceManager.fetch_resources.select { it.authorization_policy == Admin::ReadOnlyPolicy }.map(&:route_key)

    assert_equal @records.keys.sort, guarded.sort
  end
end
