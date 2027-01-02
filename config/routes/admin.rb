# frozen_string_literal: true

constraints AdminConstraint.new do
  mount_avo
  mount GoodJob::Engine, at: "/jobs"
  mount PgHero::Engine, at: "/pghero"
  mount Flipper::UI.app(Flipper) => "/feature_flags"
  mount Allgood::Engine => "/healthcheck"
  mount SolidErrors::Engine, at: "/errors", as: :solid_errors
  mount RailsPulse::Engine, at: "/pulse", as: :rails_pulse
  mount Audits1984::Engine, at: "/console_audits", as: :console_audits
end

# An AI client sends an admin here to approve it. The gate above answers 404, so
# someone signed out gets the sign-in page instead.
get "admin/avo/mcp_server/authorize", to: "admin/mcp_sign_ins#show"

mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?
