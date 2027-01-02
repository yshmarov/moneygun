# frozen_string_literal: true

require "test_helper"

class Mcp::CatalogTest < ActiveSupport::TestCase
  DOCUMENT = JSON.parse(Mcp::Catalog::DOCUMENT.read).freeze
  OPERATIONS = DOCUMENT.fetch("paths").flat_map { |path, item| item.map { |verb, operation| [operation.fetch("operationId"), path, verb] } }.freeze

  test "the tools come from the published document, not from a copy of it" do
    assert_equal Rails.root.join("config/openapi.json"), Mcp::Catalog::DOCUMENT
    assert_equal DOCUMENT.dig("info", "version"), Mcp::Catalog::VERSION
  end

  test "every documented operation is a tool or an exclusion with a reason" do
    assert_equal OPERATIONS.map(&:first).sort, (Mcp::Catalog::TOOLS.map(&:operation_id) + Mcp::Catalog::EXCLUDED.keys).sort
    assert Mcp::Catalog::EXCLUDED.values.all?(&:present?)
  end

  test "an exclusion names an operation that exists, so a rename cannot leave a stale one behind" do
    assert_empty Mcp::Catalog::EXCLUDED.keys - OPERATIONS.map(&:first)
  end

  test "every endpoint that takes an API credential is documented, so it cannot miss the catalog" do
    served = Rails.application.routes.routes.filter_map do |route|
      controller, action = route.defaults.values_at(:controller, :action)
      definition = controller && "#{controller}_controller".camelize.safe_constantize.try(:api_actions)&.fetch(action, nil)
      [controller, action] if definition&.fetch(:methods)&.intersect?(route.verb.split("|"))
    end

    assert_empty served.uniq - OPERATIONS.map { |_, path, verb| endpoint(path, verb).values_at(:controller, :action) },
                 "Document the endpoint in config/openapi.json. It then becomes a tool, unless Mcp::Catalog::EXCLUDED says why not."
  end

  # The gem's schema check refuses these first; this is the check behind it.
  test "a path argument that is not a whole record ID never becomes a path" do
    tool = Mcp::Catalog::TOOLS.find { it.name == "list_projects" }
    id = organizations(:one).to_param

    assert_includes tool.request_path({ organization_id: id }), "/#{id}/"
    ["#{id}\n../../identity", "#{id}\n", "#{id}/projects", "", nil].each do |value|
      assert_raises(Mcp::Tool::InvalidArguments, value.inspect) { tool.request_path({ organization_id: value }) }
    end
  end

  test "every tool asks for the scope its endpoint declares, and a connection can hold that scope" do
    Mcp::Catalog::TOOLS.each do |tool|
      assert_equal [declared_scope(tool.path, tool.verb)], [tool.scope], tool.name
      assert_includes [nil, *Oauth::Connection::SCOPES], tool.scope, tool.name
    end
  end

  test "an operation a person's token cannot call has to be excluded, or the catalog refuses to load" do
    document = { "paths" => {} }
    operation = { "operationId" => "listThings", "security" => [{ "organizationToken" => ["things:read"] }], "summary" => "x", "description" => "x" }

    assert_raises(ArgumentError) { Mcp::Tool.new(document, "/things.json", "get", operation) }
  end

  test "only a tool that loses something is destructive, so an assistant under a strict approval policy can still work" do
    destructive = Mcp::Catalog::TOOLS.select { it.definition.to_h.dig(:annotations, :destructiveHint) }.map(&:name)

    assert_equal Mcp::Catalog::TOOLS.select(&:destructive?).map(&:name).sort, destructive.sort
    assert Mcp::Catalog::TOOLS.select { it.verb == "delete" }.all?(&:destructive?), "A DELETE operation needs x-mcp-destructive in the document."
  end

  test "the operations left out for joining an organization need the scope no connection can hold" do
    left_out = OPERATIONS.select { |id, _, _| Mcp::Catalog::EXCLUDED[id] == Mcp::Catalog::JOINS_AN_ORGANIZATION }

    assert_equal ["invitations:respond"], left_out.map { |_, path, verb| declared_scope(path, verb) }.uniq
    assert_not_includes Oauth::Connection::SCOPES, "invitations:respond"
  end

  test "a connection can be granted every scope a personal token can, bar the one that joins an organization" do
    assert_equal User::AccessToken::SCOPES - %w[invitations:respond], Oauth::Connection::SCOPES
    assert_equal Oauth::Connection::SCOPES.sort, Doorkeeper.config.scopes.to_a.sort
  end

  test "the production image keeps the document the tools are read from" do
    ignored = Rails.root.join(".dockerignore").readlines(chomp: true).reject { it.start_with?("#", "!") }

    assert_empty ignored & %w[/config /config/ /config/* /config/openapi.json openapi.json *.json]
  end

  test "the published audit trail names the assistant among its actor kinds" do
    published = DOCUMENT.dig("components", "schemas", "AuditLogEntry", "properties", "actor", "properties", "kind", "enum")

    assert_includes AuditLog::ACTOR_KINDS, "mcp"
    assert_includes published, "mcp"
  end

  private

  def endpoint(path, verb)
    Rails.application.routes.recognize_path(path.gsub(/\{\w+\}/, "x"), method: verb.upcase)
  end

  def declared_scope(path, verb)
    route = endpoint(path, verb)
    "#{route[:controller].camelize}Controller".constantize.api_actions.fetch(route[:action]).fetch(:scope)
  end
end
