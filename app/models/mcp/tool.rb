# frozen_string_literal: true

# One REST API operation, offered to an assistant as an MCP tool. Everything
# about it comes from the operation's entry in the OpenAPI document.
class Mcp::Tool
  HINTS = {
    "get" => { read_only_hint: true, idempotent_hint: true },
    "post" => { read_only_hint: false, idempotent_hint: false },
    "patch" => { read_only_hint: false, idempotent_hint: true },
    "delete" => { read_only_hint: false, idempotent_hint: true }
  }.freeze
  # Codex refuses a destructive tool outright under approval_policy "never", so
  # only an operation that loses something it cannot restore is marked; the
  # verb says nothing about that. The OpenAPI document marks them.
  DESTRUCTIVE = "x-mcp-destructive"
  # Headers an assistant may set, by argument name. A tool result has no 304, so If-None-Match is not one.
  HEADERS = { "Idempotency-Key" => "idempotency_key" }.freeze
  # Path arguments are record IDs; anything else could name another endpoint. The
  # gem checks the schema pattern first, and request_path checks the whole value
  # again, so a path never depends on how the gem reads ^ and $.
  ID = /\A[A-Za-z0-9]{1,64}\z/
  ID_PATTERN = "^[A-Za-z0-9]{1,64}$"

  NEXT_STEP = { "type" => "string", "description" => "What the person must do next, or what the assistant should do next." }.freeze

  class InvalidArguments < StandardError; end

  attr_reader :operation_id, :verb, :path, :scope

  def initialize(document, path, verb, operation)
    @path = path
    @verb = verb
    @operation = operation
    @operation_id = operation.fetch("operationId")
    @scope = personal_token_requirement(operation).first
    @parameters = operation.fetch("parameters", []).map { inline(it, document) }
    @body = operation.dig("requestBody", "content", "application/json", "schema")&.then { inline(it, document) }
    @output_schema = success_schema(document)
    definition
  end

  def name
    operation_id.underscore
  end

  def definition
    @definition ||= define
  end

  def destructive?
    @operation.fetch(DESTRUCTIVE, false)
  end

  def request_path(arguments)
    path.gsub(/\{(\w+)\}/) do
      arguments[Regexp.last_match(1).to_sym].to_s.tap { raise InvalidArguments unless ID.match?(it) }
    end
  end

  def request_query(arguments)
    parameters_in("query").to_h { [it["name"], arguments[it["name"].to_sym]] }.compact.transform_values(&:to_s)
  end

  def request_body(arguments)
    arguments.slice(*body_properties.keys.map(&:to_sym)).to_json if @body
  end

  def request_headers(arguments)
    headers.to_h { |header, argument| ["HTTP_#{header.upcase.tr('-', '_')}", arguments[argument.to_sym]] }.compact
  end

  private

  # A connection acts as its person, so the personal-token entry of the
  # operation's security requirements names the scope it needs.
  def personal_token_requirement(operation)
    operation.fetch("security").find { it.key?("personalToken") }&.fetch("personalToken") ||
      raise(ArgumentError, "#{operation.fetch('operationId')} cannot be called by a person's token, so it needs an exclusion in Mcp::Catalog")
  end

  def define
    tool = self
    MCP::Tool.define(name:, title: @operation.fetch("summary"), description:, input_schema:, output_schema: @output_schema, annotations:) do |server_context:, **arguments|
      server_context[:server].run(tool, arguments)
    end
  end

  def description
    @operation.fetch("description")
  end

  # The shape of a successful result, so an assistant writing code against a
  # tool knows the fields. A tool that can answer without JSON has none.
  def success_schema(document)
    schemas = @operation.fetch("responses").filter_map { |status, response| response.dig("content", "application/json", "schema") || :none if status.start_with?("2") }
    return if schemas.empty? || schemas.include?(:none)

    schema = inline(schemas.uniq.sole, document)
    schema.merge("properties" => schema.fetch("properties").merge("next_step" => NEXT_STEP))
  end

  def annotations
    HINTS.fetch(verb).merge(destructive_hint: destructive?, open_world_hint: false)
  end

  def input_schema
    properties = [
      *parameters_in("path").map { [it["name"], described(it).merge("pattern" => ID_PATTERN)] },
      *parameters_in("query").map { [it["name"], described(it)] },
      *body_properties.to_a,
      *headers.map { |header, argument| [argument, described(@parameters.find { it["name"] == header })] }
    ]
    raise ArgumentError, "#{operation_id} has two arguments with one name" if properties.map(&:first).uniq!

    { type: "object", additionalProperties: false, properties: properties.to_h,
      required: parameters_in("path").pluck("name") + parameters_in("query").select { it["required"] }.pluck("name") + (@body ? @body.fetch("required", []) : []) }
  end

  def parameters_in(place)
    @parameters.select { it["in"] == place }
  end

  def headers
    HEADERS.select { |header, _| @parameters.any? { it["name"] == header } }
  end

  def body_properties
    @body ? @body.fetch("properties") : {}
  end

  def described(parameter)
    parameter.fetch("schema").merge(parameter.slice("description"))
  end

  def inline(node, document)
    case node
    when Hash
      node.key?("$ref") ? inline(document.dig(*node["$ref"].delete_prefix("#/").split("/")), document) : node.transform_values { inline(it, document) }
    when Array then node.map { inline(it, document) }
    else node
    end
  end
end
