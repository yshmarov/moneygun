# frozen_string_literal: true

match "/mcp", to: "mcp/server#handle", via: %i[get post delete options], as: :mcp, format: false

# RFC 9728 puts the document for a resource at /mcp under the suffixed path. Some clients only try the bare one.
match "/.well-known/oauth-protected-resource/mcp", to: "mcp/resource_metadata#show", via: %i[get options], as: :mcp_resource_metadata, format: false
match "/.well-known/oauth-protected-resource", to: "mcp/resource_metadata#show", via: %i[get options], format: false
