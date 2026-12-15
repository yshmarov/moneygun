# API

Moneygun has a JSON API for projects, members, invitations, the audit trail and billing. It is machine-readable: [`config/openapi.json`](../config/openapi.json) is an OpenAPI 3.1 document that every client generator and assistant can read, and it is served from `/openapi.json`. A test (`test/integration/openapi_contract_test.rb`) checks the document against the real responses and against the scope each action enforces, so it cannot drift.

Everything the API does is the web application's own behavior, reached with a token instead of a session: the same authorization policies, the same organization scoping, the same audit log.

## Credentials

There are two kinds of token. Both are sent as `Authorization: Bearer <token>`, both expire after 90 days, and both show the secret exactly once, at creation. Only a SHA-256 digest is stored, so a lost token is replaced, not recovered.

|                        | Personal token                                          | Organization token               |
| ---------------------- | ------------------------------------------------------- | -------------------------------- |
| Prefix                 | `mg_pat_`                                               | `mg_oat_`                        |
| Belongs to             | A user                                                  | One organization                 |
| Created at             | Account menu, API tokens (`/me/access_tokens`)          | The organization's settings page |
| Created by             | The user                                                | An organization administrator    |
| Acts as                | The user, with their current role in each organization  | No one: its scopes alone decide  |
| Survives staff changes | No: it stops when the user is banned, deleted or leaves | Yes                              |
| Limit                  | 20 active per user                                      | 20 active per organization       |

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

A project created by an organization token has no creator membership (`Project#membership` is nil). The audit log names the token instead.

A personal token needs both the scope and the role the web application would ask for: reading or writing projects, inviting people, reading billing and so on need an administrator; the audit trail also allows viewers. A missing scope answers `403 insufficient_scope` and the `WWW-Authenticate` header names the scope. A role problem answers `403 forbidden`.

## Endpoints

Start with `GET /identity.json`: it returns the token's scopes and expiry and the organizations it reaches, each with links to the collections it can read. Use the obfuscated ids it returns in every other path.

| Operation                                | Method and path                                                                                                              | Scope                           |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------- |
| Discover organizations                   | `GET /identity.json`                                                                                                         | none                            |
| Create an organization                   | `POST /organizations.json`                                                                                                   | `organizations:create`          |
| Rename an organization                   | `PATCH /organizations/:id/profile.json`                                                                                      | `organizations:write`           |
| List, read projects                      | `GET /organizations/:id/projects.json`, `.../projects/:id.json`                                                              | `projects:read`                 |
| Create, update, delete a project         | `POST`, `PATCH`, `DELETE` on the same paths                                                                                  | `projects:write`                |
| List members                             | `GET /organizations/:id/members.json`                                                                                        | `members:read`                  |
| List, create, revoke, resend invitations | `GET`, `POST /organizations/:id/invitations.json`, `DELETE .../invitations/:id.json`, `POST .../invitations/:id/resend.json` | `members:read`, `members:write` |
| Audit trail                              | `GET /organizations/:id/audit_logs.json`                                                                                     | `audit_log:read`                |
| Billing status                           | `GET /organizations/:id/subscriptions.json`                                                                                  | `billing:read`                  |
| Checkout link                            | `POST /organizations/:id/subscriptions/checkout.json`                                                                        | `billing:write`                 |
| Billing portal link                      | `POST /organizations/:id/subscriptions/billing_portal.json`                                                                  | `billing:write`                 |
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

Enable them from the Flipper UI at `/feature_flags` (admin only).

## Audit trail

Calls through a token are audited like any other action. Entries made by a token have the actor kind `api`; for a personal token the actor is the user's membership and for an organization token it is the token itself. Reading metadata, creating a checkout or portal link, creating an organization and token creation or revocation each write an `integration.*` entry. Organization tokens (name, scopes, last four characters, dates, never a secret) are included in an organization's data export.

## Adding an endpoint

1. Declare it in its controller: `allow_api_access :index, scope: "projects:read"`. A request with a token reaches only declared actions.
2. Branch on `Current.access_token` to render JSON, keep `authorize`/`authorize_api` so policies still apply, and use `api_body` for the request body allowlist.
3. Add the operation, with a complete response example, to `config/openapi.json`. The contract test fails if an operation's `security` entry does not match the declared scope, if an example does not validate against its schema, or if a declared action is missing from the document.
4. Add the scope to `User::AccessToken::SCOPES` (and `Organization::AccessToken::SCOPES` if organization tokens may hold it), with its label under `integrations.scopes` in `config/locales`.
