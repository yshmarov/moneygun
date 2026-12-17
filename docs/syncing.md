# Keeping Moneygun and its descendants current

Moneygun is the reusable Rails SaaS foundation. EthicsPortal is a production application that exercises it and is a source of proven generic patterns; it is not a Git parent of Moneygun, and its whistleblowing domain is deliberately excluded.

## Review production learnings from EthicsPortal

Keep both repositories checked out. From Moneygun, run:

```bash
bin/sync-audit ../../ethicsportal.eu
```

Or point to any checkout:

```bash
ETHICSPORTAL_PATH=/path/to/ethicsportal.eu bin/sync-audit
```

The command reads `config/ethicsportal_sync.yml`, shows commits made after the last reviewed EthicsPortal revision, warns when the source checkout has uncommitted changes, and classifies the maintained path inventory as `compare`, `adapt`, or `exclude`.

After reviewing every new source commit, port generic behavior with Moneygun's names and contracts, run `bin/ci`, then update `last_reviewed_revision` to the exact EthicsPortal commit reviewed. `bin/sync-audit --check` exits non-zero when the recorded revision is behind the source checkout, so it can be used in a local maintenance check.

The recorded revision means every commit through that point was classified, not that every changed file was copied. A review ends in one of three outcomes:

- **Adopt** when the behavior and contract are generic.
- **Adapt** when the production lesson is generic but EthicsPortal's model names, upload flow, deployment identity, or notification channel are not.
- **Exclude** when the change implements whistleblowing, legal/compliance content, or an EthicsPortal-only infrastructure decision.

The October 2026 review is the reference example. Moneygun adopted the runtime and dependency upgrades, session-token rotation safety, mandatory 2FA on platform administration, audit and AppSignal reporting for admin grants, SSO denial diagnostics, sudo fixes, CSP and rate-limit hardening, exact secret filtering, real Permissions-Policy headers, no-store tenant pages, upload scan recovery, metadata stripping by detected type, PDF revision removal, encrypted database backups, restore verification, Action Cable encryption, cron check-ins, CI cleanup, container limits, and dependency cooldowns. It adapted EthicsPortal's signed-ID fix by binding browser direct uploads to the authenticated user instead of disabling direct uploads, because Moneygun's Dropzone is a supported template component.

That review deliberately excluded EthicsPortal's per-blob evidence encryption and cross-region evidence mirror. They are coupled to reporter evidence, a maintained fork of `active_storage_encryption`, and an application-specific storage topology. Moneygun still protects its generic uploads with authorization, short-lived URLs, malware scanning, metadata removal, non-cacheable private responses, and encrypted database backups. Revisit the exclusion when the encryption package has a stable upstream release and a generic direct-upload ownership contract.

The December 2026 review covered EthicsPortal through `7dd577c24`, one pull request per area:

- **Account security:** organizations can require two-factor authentication, sudo is asked before the action, sessions end for banned accounts, and email-change codes have a guess limit. Mail goes out in the reader's language, and a deleted organization's files and exports stop being served.
- **Enterprise identity:** SAML assertions are bound to Moneygun's own AuthnRequest. Emailed-code sessions end once SSO is enforced, and SCIM deprovisioning and reactivation are safer.
- **Runtime:** client headers and malformed requests no longer cause 500s. Production gets a query timeout and an honest container-aware health check. The container gets more memory and journald logging, and mail to reserved test domains is stopped.
- **CI and tests:** workflows run with read-only tokens, Turbo-settled system tests and a no-sleep rule. New migrations are replayed before deploy, and fewer Actions minutes are spent.
- **Forms and accessibility:** hints and errors are linked to their fields, groups are labelled, borders reach 3:1 contrast, stacks use gap, and the app is on daisyUI 5.8.3.
- **Admin panel:** PgHero 4 query stats work and old stats are pruned. Flipper groups reach their actors, and Avo search and actions behave correctly.
- **Billing and the rest:** past-due renewals keep access while Stripe retries, checkout accepts only configured active prices, and the billing button is named after invoices. Data exports handle non-Latin organization names, Gemfile.lock carries checksums, and Trusted Types violations are sampled in report-only mode before any enforcement.

That review declined EthicsPortal's change that lets a verified domain's IdP sign in any existing account at that domain: it contradicts the rule that a tenant IdP never silently adopts a pre-existing global user.

The integrations were ported afterwards from the same revision, in three pull requests: personal and organization API tokens with a JSON API ([api.md](api.md)), outgoing webhooks ([api.md](api.md#webhooks)), and an OAuth and MCP server for AI assistants ([mcp.md](mcp.md)). Moneygun differs from EthicsPortal on purpose in two places: organization tokens may create and edit projects, and personal tokens and assistant connections keep working for people whose organization enforces SSO. Interactive MCP App cards, assistant prompts and skills, and the ChatGPT-specific rules about checkout were not ported.

The rest of that review followed in December 2026:

- **Mini-app boundary:** the example projects feature became the `ProjectManagement` module, which shows the pattern and can be removed in one go ([mini-app-pattern.md](mini-app-pattern.md)).
- **Watching production:** errors are recorded in the app's own database, the operator is emailed about new errors and an uptime monitor that stopped calling, and the host itself can report crashes and load to a webhook or by email ([deployment.md](deployment.md)).
- **New accounts:** campaign source and a welcome email for people who sign up on their own ([authentication.md](authentication.md)).
- **Agreements:** only the first acceptance is enforced; a newer version is offered in a banner ([agreements.md](agreements.md)).
- **Billing:** plans by lookup key, `bin/rails stripe:setup`, and optional tax with reverse charge ([stripe-integration.md](stripe-integration.md)). EthicsPortal also copies an organization's VAT number to Stripe; Moneygun's organizations have no such field, so customers enter it at checkout.
- **Tooling:** a Lefthook pre-commit hook ([linting.md](linting.md)) and the `mock_saml_idp` gem ([enterprise-identity.md](enterprise-identity.md)).

Two things were left open on purpose:

- the Avo authorization, menu and advanced-search plugins, which are paid;
- a threat model in `SECURITY.md`, which each application has to write for itself.

A second December review covered EthicsPortal through `3bfaabfd0`, one pull request per area:

- **Small fixes:** a malformed API body gets 400, an unknown membership role 422, and jobs whose records can't load because the database dropped are retried. Organization logos load lazily, and the MCP Origin check is left to the gem. Crass 1.0.10 and rack-mini-profiler 6, whose `?pp=agent` gives a Markdown profile.
- **Tooling:** templates are checked against Herb's lint rules, and the Ruby base image, CI database and image builder no longer come from Docker Hub.
- **Watching production without a supplier:** Moneygun dropped AppSignal. Errors from the server and from browsers go to the app's own store (solid_errors 0.11), `/health` names scheduled jobs that stopped running, `bin/log-stats` lists slow endpoints from the logs, and the operator is emailed when someone becomes or signs in as a platform admin ([deployment.md](deployment.md)).
- **Uptime monitor and status page:** an optional Cloudflare Worker with a D1 database that probes the app from outside, alerts through the same webhook and email as the host checks, and serves a public status page with planned maintenance ([uptime.md](uptime.md)).
- **Website analytics:** optional first-party analytics in D1 with Moneygun's own small script and no outside service, plus Organization structured data ([analytics.md](analytics.md)). EthicsPortal still loads Plausible's script and forwards to Plausible; Moneygun does neither.

That review excluded EthicsPortal's demo requests, its data processing agreement and compliance documents, a lock bump for its own file-encryption fork, and a rollback note that only applied to its deployment.

Never merge the EthicsPortal branch into Moneygun or copy an entire directory. The repositories have different products, schemas, routes, translations, and deployment identities. Copying is appropriate only for self-contained files that are genuinely identical; otherwise adapt and test the behavior.

Run the audit against a committed EthicsPortal revision. If the source checkout is dirty, the command reports that fact; do not copy those working-tree files. Review `git show <revision>:<path>` or a clean worktree so the recorded SHA is reproducible.

The `website/` exclusion refers to EthicsPortal's product content, localization matrix, directory integrations, and compliance pages. Moneygun owns its own small Hugo skeleton and may adopt generic build or deployment improvements without copying that content.

## Pull Moneygun updates into an application

An application built from Moneygun should retain its own `origin` and add Moneygun as `moneygun`:

```bash
git remote add moneygun https://github.com/yshmarov/moneygun.git
git fetch moneygun
git switch -c maintenance/moneygun-sync
git merge --no-commit --no-ff moneygun/main
```

Resolve conflicts in favor of the application's business behavior while retaining generic security, lifecycle, CI, and operations improvements. Before committing, review the staged result and run the application's full suite:

```bash
git diff --staged
bin/ci
git commit
git push -u origin HEAD
```

Open a pull request in the application repository. Do not push the merge directly to its default branch unless that repository's shipping policy explicitly calls for it.

## What stays application-owned

Each application owns its business models and workflows, tenant-specific authorization decisions, product copy, pricing, legal content, data-retention rules, hostnames, credentials, external service activation, and smoke-test scenarios. Moneygun supplies configurable primitives and safe defaults; a green Moneygun suite does not prove a downstream deployment is configured or reachable.
