# API

Moneygun has a JSON API for projects, members, invitations, the audit trail and billing. It is machine-readable: [`config/openapi.json`](../config/openapi.json) is an OpenAPI 3.1 document that every client generator and assistant can read, and it is served from `/openapi.json`. A test (`test/integration/openapi_contract_test.rb`) checks the document against the real responses and against the scope each action enforces, so it cannot drift.

Everything the API does is the web application's own behavior, reached with a token instead of a session: the same authorization policies, the same organization scoping, the same audit log.

## Credentials

There are two kinds of token. Both are sent as `Authorization: Bearer <token>`, both expire after 90 days, and both show the secret exactly once, at creation. Only a SHA-256 digest is stored, so a lost token is replaced, not recovered.

|                        | Personal token                                          | Organization token                |
| ---------------------- | ------------------------------------------------------- | --------------------------------- |
| Prefix                 | `mg_pat_`                                               | `mg_oat_`                         |
| Belongs to             | A user                                                  | One organization                  |
| Created at             | Account menu, API tokens (`/me/access_tokens`)          | The organization page, API tokens |
| Created by             | The user                                                | An organization administrator     |
| Acts as                | The user, with their current role in each organization  | No one: its scopes alone decide   |
| Survives staff changes | No: it stops when the user is banned, deleted or leaves | Yes                               |
| Limit                  | 20 active per user                                      | 20 active per organization        |

Creating or revoking a token asks for sudo (a fresh confirmation of the person's identity). Revocation takes effect on the next request.

An app built from Moneygun should rename the prefixes (`PREFIX` in `app/models/user/access_token.rb` and `app/models/organization/access_token.rb`) (the `WWW-Authenticate` realm already follows `site.name` in `config/settings.yml`).

### What stops a token

A token is refused with `401 invalid_token` when it is unknown, expired or revoked, or when its owner can no longer use it: a banned or erased user. Enforced single sign-on does not stop personal tokens: it governs browser sign-in, so end the person's membership (by hand or through SCIM) to cut their tokens off. An organization token stops when its organization is deleted. A personal token also stops reaching an organization when the user's membership there is deactivated or removed (the organization then answers `404`). If an organization requires two-factor authentication and the token's user has not set it up, personal tokens get `403 two_factor_required` for that organization; organization tokens are not affected.

## Scopes

A scope is chosen when a token is created and cannot be changed afterwards. Write scopes are never preselected.

| Scope                  | Allows                                              | Personal | Organization |
| ---------------------- | --------------------------------------------------- | -------- | ------------ |
| `projects:read`        | List and read projects                              | yes      | yes          |
| `projects:write`       | Create, update, delete projects                     | yes      | yes          |
| `members:read`         | List members and pending invitations                | yes      | yes          |
| `members:write`        | Invite, resend, revoke invitations                  | yes      | yes          |
| `audit_log:read`       | Read the audit trail                                | yes      | yes          |
| `billing:read`         | Read subscription status                            | yes      | yes          |
| `billing:write`        | Create checkout and billing portal links            | yes      | yes          |
| `organizations:write`  | Rename the organization                             | yes      | yes          |
| `organizations:create` | Create an organization                              | yes      | no           |
| `invitations:respond`  | List, accept and decline the user's own invitations | yes      | no           |
| `webhooks:read`        | List webhooks and their deliveries                  | yes      | yes          |
| `webhooks:write`       | Create, change, delete webhooks, send tests, retry  | yes      | yes          |

A project created by an organization token has no creator membership (`Project#membership` is nil). The audit log names the token instead.

A personal token needs both the scope and the role the web application would ask for: reading or writing projects, inviting people, reading billing and so on need an administrator; the audit trail also allows viewers. A missing scope answers `403 insufficient_scope` and the `WWW-Authenticate` header names the scope. A role problem answers `403 forbidden`.

## Endpoints

Start with `GET /identity.json`: it returns the token's scopes and expiry and the organizations it reaches, each with links to the collections it can read. Use the obfuscated ids it returns in every other path.

| Operation                                | Method and path                                                                                                              | Scope                           |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------- |
| Discover organizations                   | `GET /identity.json`                                                                                                         | none                            |
| Create an organization                   | `POST /organizations.json`                                                                                                   | `organizations:create`          |
| Rename an organization                   | `PATCH /organizations/:id/profile.json`                                                                                      | `organizations:write`           |
| List, read projects                      | `GET /organizations/:id/project_management/projects.json`, `.../projects/:id.json`                                           | `projects:read`                 |
| Create, update, delete a project         | `POST`, `PATCH`, `DELETE` on the same paths                                                                                  | `projects:write`                |
| List members                             | `GET /organizations/:id/members.json`                                                                                        | `members:read`                  |
| List, create, revoke, resend invitations | `GET`, `POST /organizations/:id/invitations.json`, `DELETE .../invitations/:id.json`, `POST .../invitations/:id/resend.json` | `members:read`, `members:write` |
| Audit trail                              | `GET /organizations/:id/audit_logs.json`                                                                                     | `audit_log:read`                |
| Billing status                           | `GET /organizations/:id/subscriptions.json`                                                                                  | `billing:read`                  |
| Checkout link                            | `POST /organizations/:id/subscriptions/checkout.json`                                                                        | `billing:write`                 |
| Billing portal link                      | `POST /organizations/:id/subscriptions/billing_portal.json`                                                                  | `billing:write`                 |
| List, read webhooks                      | `GET /organizations/:id/webhooks.json`, `.../webhooks/:id.json`                                                              | `webhooks:read`                 |
| Create, update, delete a webhook         | `POST /organizations/:id/webhooks.json`, `PATCH`, `DELETE .../webhooks/:id.json`                                             | `webhooks:write`                |
| Rotate secret, send a test event         | `POST .../webhooks/:id/rotate.json`, `POST .../webhooks/:id/test.json`                                                       | `webhooks:write`                |
| List, retry deliveries                   | `GET .../webhooks/:id/deliveries.json`, `POST .../webhooks/:id/deliveries/:delivery_id/retry.json`                           | `webhooks:read`, `:write`       |
| Your invitations                         | `GET /me/invitations.json`, `PATCH /me/invitations/:id/accept.json`, `.../decline.json`                                      | `invitations:respond`           |

Only these paths are reachable with a token, and only as JSON. Any other path, or the HTML form of these, answers `404`. Request bodies are strict: an unknown field answers `400 invalid_request` instead of being ignored, and files, secrets, money and contact fields on projects cannot be written at all. Responses carry scalar fields only: no files, no secrets, and the audit trail lists who did what and when, never the changed values.

Checkout takes a `price_id` and only accepts the plans the application offers. It returns a Stripe-hosted link for a person to open; it never charges anyone itself. An organization that already subscribes gets `409 already_subscribed`, and a portal link for an organization without a subscription gets `409 no_subscription`. When payments are not configured, both answer `404`.

## Errors

Every error has the same shape and carries a stable code, never a message.

```json
{ "error": { "code": "insufficient_scope" } }
```

A validation error also names the offending fields, without echoing their values.

```json
{ "error": { "code": "validation_failed", "fields": ["name"] } }
```

| Status | Codes                                                                                                                      |
| ------ | -------------------------------------------------------------------------------------------------------------------------- |
| 400    | `invalid_request` (malformed query, cursor or body, unknown field)                                                         |
| 401    | `invalid_token`                                                                                                            |
| 403    | `insufficient_scope`, `forbidden`, `agreement_required`, `two_factor_required`                                             |
| 404    | `not_found` (also: wrong organization, API suspended for the organization)                                                 |
| 409    | `idempotency_key_reused`, `idempotency_key_in_progress`, `invitation_unavailable`, `already_subscribed`, `no_subscription` |
| 422    | `validation_failed`                                                                                                        |
| 429    | `rate_limited` (with `Retry-After`)                                                                                        |
| 503    | `temporarily_unavailable` (with `Retry-After`)                                                                             |

## Pagination

Collections return `{"data": [...], "next_cursor": "..."}`, and the same next page in a `Link: <...>; rel="next"` header. Follow the link unchanged. `limit` is 1 to 100 (default 50). A cursor is signed, expires after an hour, and only works for the token, path and filters it was issued for. `next_cursor` is `null` on the last page. The audit trail also takes `created_after` and holds entries back for about a minute, so a collector resuming from its last timestamp cannot skip a slow write.

## Caching

Responses carry a weak `ETag`. Send it back as `If-None-Match` to get `304 Not Modified` with no body. Token responses are `Cache-Control: no-store`, and a 304 still counts toward rate limits.

## Idempotency

Send an `Idempotency-Key` header (1 to 255 printable characters) on `POST` requests. Repeating the same request with the same key within 24 hours returns the first response with `Idempotent-Replayed: true` instead of acting twice. Only successes and validation errors are stored; any other outcome releases the key so the request can be retried. The same key with a different request answers `409 idempotency_key_reused`, and a retry while the first request is still running answers `409 idempotency_key_in_progress`. Keys belong to one token. A replay is still refused if the organization has since lost access.

## Rate limits

120 requests per minute per IP address before authentication, then 60 per minute per token. Creating an organization is also limited to 10 per minute per user, and invitation actions have their own limits. A limited request answers `429` with `Retry-After`. The "last used" time on the token list is recorded at most once a minute.

## Stop flags

Two Flipper flags let an operator stop the API without a deploy.

- `integrations_paused` (global): every API request answers `503 temporarily_unavailable` with a `Retry-After`. Use it during an incident.
- `integrations_blocked` (per organization): that organization's API answers `404`, as if it did not exist, and it cannot hold or create tokens. Use it to cut off one organization.

A third flag, `mcp_paused` (global), stops only AI assistant connections (see [MCP](mcp.md)); the API itself keeps working.

A mini-app has a flag of its own (`project_management_disabled`), which closes its endpoints along with its pages: see [Mini-app pattern](mini-app-pattern.md#the-switch).

Enable them from the Flipper UI at `/feature_flags` (admin only).

## Audit trail

Calls through a token are audited like any other action. Entries made by a token have the actor kind `api`, and entries made by an AI assistant connection have `mcp` (see [MCP](mcp.md)); for a personal token the actor is the user's membership and for an organization token it is the token itself. Reading metadata, creating a checkout or portal link, creating an organization and token creation or revocation each write an `integration.*` entry. Organization tokens (name, scopes, last four characters, dates, never a secret) are included in an organization's data export.

## Adding an endpoint

1. Declare it in its controller: `allow_api_access :index, scope: "projects:read"`. A request with a token reaches only declared actions.
2. Branch on `Current.access_token` to render JSON, keep `authorize`/`authorize_api` so policies still apply, and use `api_body` for the request body allowlist.
3. Add the operation, with a complete response example, to `config/openapi.json`. The contract test fails if an operation's `security` entry does not match the declared scope, if an example does not validate against its schema, or if a declared action is missing from the document.
4. Add the scope to `User::AccessToken::SCOPES` (and `Organization::AccessToken::SCOPES` if organization tokens may hold it), with its label under `integrations.scopes` in `config/locales`.

## Webhooks

A webhook sends a signed `POST` to an HTTPS address of yours when something happens in an organization, so a system does not have to poll. Administrators manage them under the organization's settings (Webhooks), and the API manages the same objects with `webhooks:read` and `webhooks:write`, for personal and organization tokens alike. An organization has up to 10 webhooks, and they belong to the organization, so they keep working when staff change.

### Events

| Event             | Sent when                                                                                                                     |
| ----------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `project.created` | A project is created, from the web application, the API or any other code                                                     |
| `project.updated` | A project changes in a field the API reports (name, description, status, priority, category, active, dates, completion, tags) |
| `project.deleted` | A project is deleted. The event still carries the project as it was                                                           |
| `webhook.test`    | You ask for a test event. Always allowed, whatever events the webhook chose                                                   |

A change to a file, a secret, money or a contact field alone sends nothing: those are outside the API, so a webhook cannot reveal them. Deleting a whole organization sends nothing. The payload is the project snapshot without its links, so it needs no host to build:

```json
{
  "id": "bCdEfg",
  "type": "project.updated",
  "created_at": "2026-11-09T16:42:00Z",
  "data": { "id": "pQrStu", "organization_id": "gHiJkl", "name": "Website relaunch", "status": "in_progress" }
}
```

(`data` carries every field of the API's project, abbreviated here.) `config/openapi.json` describes the payloads under `webhooks` and the management operations under `paths`.

### Verifying a delivery

Moneygun signs every request as [Standard Webhooks](https://www.standardwebhooks.com), so a library for your language verifies it. Each request has `webhook-id` (the event ID, the same on every retry), `webhook-timestamp` (seconds, set for each attempt) and `webhook-signature` (`v1,` and a base64 HMAC-SHA256 of `webhook-id.webhook-timestamp.raw body`, keyed with the base64-decoded part of the secret after `whsec_`). Check the signature against the raw body, reject old timestamps, and deduplicate by `webhook-id`: delivery is at least once and not ordered.

The signing secret is shown once, when the webhook is created or its secret rotated. Rotating replaces it immediately, with no overlap, and cancels deliveries still waiting under the old secret. Secrets, destinations and event payloads are encrypted in the database.

### Where deliveries may go

The address must be `https` on port 443 with a public host, without credentials or a fragment. Before each attempt Moneygun resolves the host again and refuses private, loopback, link-local, reserved and mixed answers, connects to the address it checked, ignores proxy settings, never follows redirects, and gives up after 5 seconds of connecting or silence and 15 seconds in all. A refused destination fails permanently (`unsafe_destination`); a network problem is `connection_failed`.

### Retries and health

A response in the 2xx range is a success. Anything else is retried after 1 minute, 5 minutes, 30 minutes, 2 hours, 6 hours and 24 hours, then the delivery is `failed`. A failure never disables a webhook. The first permanent failure marks it as failing (`failing_since`) and tells the organization's administrators once, in the application and by email, without naming the webhook or its destination. A later success, or a change to its destination, secret, events or enabled state, ends the episode.

Changing the destination, secret, events or enabled state cancels deliveries still waiting under the old configuration. Failed and cancelled deliveries can be retried from the webhook page or with `POST .../deliveries/:delivery_id/retry.json` (any other delivery answers `409 not_retryable`); a retry runs against the current configuration. Delivery history is kept for 30 days. The stop flags apply: while `integrations_paused` is on, or the organization is blocked, nothing is sent and retries wait; a webhook can still be inspected and deleted in the web application.

Each attempted send also writes one line to the application log, which production keeps for 30 days: `webhook_attempt result=failure reason=http attempt=2 duration_ms=512 queue_delay_ms=2000`. `result` is `success` or `failure`, `reason` is one of `http`, `connection_failed`, `unsafe_destination` or `interrupted`, `attempt` above 1 is a retry, `duration_ms` covers destination checks, DNS and HTTP, and `queue_delay_ms` is the delay beyond the scheduled time. The line holds no organization, endpoint, event ID, URL, secret, response body or exception message. Cancelled, paused and duplicate jobs that attempt nothing write no line. The core publishes each attempt as a `deliver.webhooks` notification, which `config/initializers/webhooks.rb` turns into that line.

Creating, changing, rotating and testing a webhook are limited to 20 a minute per organization, and each creation, change and removal is audited (`integration.webhook_created`, `integration.webhook_updated`, `integration.webhook_removed`), as the API's actor when a token made it. Webhook configuration is in an organization's data export without secrets and with only the destination's host.

### Adding your own event type

1. Add the name to `WebhookEndpoint::EVENTS` in `app/models/webhook_endpoint.rb`, and to the event lists in `config/openapi.json` (the `ProjectEvent`-style payload schema, `Webhook`, `WebhookCreateInput`, `WebhookUpdateInput` and `Delivery`). The contract test compares the lists.
2. Record it where the change happens, in the same transaction, so every way of making the change reports it and a rollback reports nothing. `app/models/project_management/project/events.rb` is the pattern:

   ```ruby
   organization.integration_events.create!(owner: organization, event_type: "invoice.paid", data: snapshot)
   ```

   Guard it with `Integrations.delivering?(organization)` so an organization with no enabled webhook records nothing, keep the snapshot to fields you would return from the API, and skip it while the organization itself is being deleted. For something a scheduled job raises, pass a `deduplication_key` (unique per event) so a rerun cannot announce it twice.

3. The event is dispatched after the transaction commits; a recurring job (`Integrations::SweepJob`) recovers dispatches and deliveries a queue outage lost and expires events after 30 days.
4. Rename the user agent (`WebhookEndpoint.user_agent`) for your product.

Generic delivery logic lives in `app/models/webhooks/` and knows nothing about projects; the application's rules live on `WebhookEndpoint` and `IntegrationEvent`.
