# frozen_string_literal: true

# The tools on offer: every operation in the published OpenAPI document, in its
# order, unless EXCLUDED says why not. A documented endpoint needs no second
# definition here, so an operation added to config/openapi.json becomes a tool
# without a change in this file.
#
# Read when the module loads, so a production image built without the document
# fails to boot instead of failing the first tool call.
module Mcp::Catalog
  DOCUMENT = Rails.root.join("config/openapi.json")
  JOINS_AN_ORGANIZATION = "Accepting an invitation joins an organization the person never ticked, so no connection can hold invitations:respond."
  EXCLUDED = {
    "listMyInvitations" => JOINS_AN_ORGANIZATION,
    "acceptInvitation" => JOINS_AN_ORGANIZATION,
    "declineInvitation" => JOINS_AN_ORGANIZATION
  }.freeze

  document = JSON.parse(DOCUMENT.read)
  VERSION = document.fetch("info").fetch("version")
  TOOLS = document.fetch("paths").flat_map do |path, operations|
    operations.filter_map { |verb, operation| Mcp::Tool.new(document, path, verb, operation) unless EXCLUDED.key?(operation.fetch("operationId")) }
  end.freeze
end
