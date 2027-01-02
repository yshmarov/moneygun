# frozen_string_literal: true

ActiveRecordDoctor.configure do
  framework_tables = [
    "schema_migrations",
    /^action_mailbox_/,
    /^action_text_/,
    /^active_storage_/,
    /^avo_/,
    /^good_job/,
    /^nondisposable_/,
    /^noticed_/,
    /^pay_/,
    /^pghero_/,
    /^rails_pulse_/,
    /^console1984_/,
    /^audits1984_/,
    /^refer_/,
    /^solid_/
  ]

  framework_models = [
    /^ActionMailbox::/,
    /^ActionText::/,
    /^ActiveStorage::/,
    /^Avo::/,
    /^GoodJob::/,
    /^Nondisposable::/,
    /^Noticed::/,
    /^Pay::/,
    /^PgHero::/,
    /^RailsPulse::/,
    /^Console1984::/,
    /^Audits1984::/,
    /^Refer::/,
    /^Solid/
  ]

  global :ignore_tables, framework_tables
  global :ignore_models, framework_models

  detector :extraneous_indexes, enabled: false
  detector :incorrect_dependent_option, enabled: false
  # A webhook address is stored encrypted, so its column must hold more than the address may.
  detector :incorrect_length_validation, ignore_attributes: ["User.name", "Organization.name", "WebhookEndpoint.url"]
  detector :missing_presence_validation, enabled: false
  detector :postgres_timestamps_without_time_zone, enabled: false
  # Doorkeeper's tables: a grant or token is created and revoked, never edited.
  detector :table_without_timestamps, ignore_tables: framework_tables + %w[oauth_access_grants oauth_access_tokens]
end
