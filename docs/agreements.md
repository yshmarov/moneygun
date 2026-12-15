# Agreement versions

The `agreements` gem owns current-version lookup, append-only acceptance evidence, stale-submission protection, and safe return paths. Moneygun owns its agreement keys, legal copy, routes, authorization, and UI. Each acceptance stores the exact statement the person saw and its language, next to the version.

The starter migration intentionally uses `https://example.com` document URLs. Replace those references with the application's final, externally hosted Terms, Privacy Notice, and DPA URLs before the migration reaches production. Never rewrite a version after it may have acceptances: a correction is always a new version.

## Publish a later version

1. Publish the documents at their own permanent URLs and check that they load.
2. Add the version to `db/seeds/agreements.rb`, so fresh databases have it.
3. Add an irreversible data migration that inserts the same key, version, statement and documents. Production runs migrations, not seeds. Define a small model inside the migration rather than using the application's.
4. If the statement changed, update it in every language in the same release.

The newest version becomes the current one on deploy. Set `effective_at` on it to wait for a date. Leave earlier versions and acceptances alone: they are the evidence.

## Only the first acceptance is enforced

A person or organization that never accepted an agreement is sent to the acceptance page, and their tokens are refused with `agreement_required`. One that accepted any earlier version keeps working under it, in the browser, through the API and with webhooks, and sees a banner offering the new version. The owner of an organization gets the button; other members are told that the owner has to accept.

New people and organizations accept the current version when they sign up.

Say the same in your Terms: what happens when they change, and which version applies until the new one is accepted.

### Enforcing the latest version instead

If a new version must be accepted before anyone continues, change `version: :any` to `version: :current` in three places: `AgreementSubject#agreement_satisfied?`, `ApplicationController#require_user_terms` and `OrganizationAgreements#require_organization_agreement`. Everyone is then stopped at the acceptance page as soon as the version is live, and every API token and webhook of an organization stops until its owner accepts.
