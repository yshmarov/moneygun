# frozen_string_literal: true

require Rails.root.join("lib/drop_forwarded_header")

Rails.application.config.middleware.insert_before ActionDispatch::RemoteIp, DropForwardedHeader
