# frozen_string_literal: true

require Rails.root.join("lib/request_body_limit")

# Rack::MethodOverride is the first middleware that can read a request body.
Rails.application.config.middleware.insert_before Rack::MethodOverride, RequestBodyLimit
