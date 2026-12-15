# frozen_string_literal: true

require "test_helper"

class DataExportTest < ActiveSupport::TestCase
  test "generates a downloadable ZIP with generic organization data" do
    export = DataExport.create!(organization: organizations(:one), membership: memberships(:one))

    DataExport::GenerateJob.perform_now(export)

    assert_predicate export.reload, :downloadable?
    Zip::File.open_buffer(export.file.download) do |zip|
      assert_includes zip.entries.map(&:name), "organization.json"
      assert_includes zip.entries.map(&:name), "memberships.json"
      assert_includes zip.entries.map(&:name), "projects.json"
    end
  end

  test "lists organization tokens by metadata only, never secrets, and no personal tokens" do
    org_token = organizations(:one).access_tokens.create!(name: "Automation", scopes: %w[projects:read])
    personal = users(:one).access_tokens.create!(name: "Personal laptop", scopes: %w[projects:read])
    export = DataExport.create!(organization: organizations(:one), membership: memberships(:one))

    DataExport::GenerateJob.perform_now(export)

    Zip::File.open_buffer(export.reload.file.download) do |zip|
      body = zip.read("api_tokens.json")
      listed = JSON.parse(body)

      assert_equal ["Automation"], listed.pluck("name")
      assert_equal %w[projects:read], listed.first["scopes"]
      [org_token.token, org_token.token_digest, personal.token_digest, "Personal laptop"].each { assert_not_includes body, it }
    end
  end

  test "lists webhook configuration only: never the signing secret or the destination's path" do
    endpoint = organizations(:one).webhook_endpoints.create!(name: "Dashboard", url: "https://receiver.example/key-in-the-path?token=abc", events: %w[project.created])
    export = DataExport.create!(organization: organizations(:one), membership: memberships(:one))

    DataExport::GenerateJob.perform_now(export)

    Zip::File.open_buffer(export.reload.file.download) do |zip|
      body = zip.read("webhooks.json")
      listed = JSON.parse(body)

      assert_equal ["Dashboard"], listed.pluck("name")
      assert_equal "receiver.example", listed.first["host"]
      assert_equal %w[project.created], listed.first["events"]
      [endpoint.secret, "key-in-the-path", "token=abc"].each { assert_not_includes body, it }
    end
  end

  test "a non-Latin organization name still gives the export a named file" do
    organization = organizations(:one)
    organization.update!(name: "Българска компания")
    export = DataExport.create!(organization:, membership: memberships(:one))

    assert_match(/\Aorganization-data-export-\d{4}-\d{2}-\d{2}\.zip\z/, export.filename)
  end

  test "rejects a membership from another organization" do
    export = DataExport.new(organization: organizations(:one), membership: memberships(:two))
    assert_not export.valid?
  end
end
