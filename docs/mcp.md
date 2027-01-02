# AI assistants (MCP)

People can connect an AI assistant (ChatGPT, Claude, Cursor and others) to their account. The assistant signs in through OAuth 2.1, then calls the same operations as the [API](api.md) through the Model Context Protocol at `/mcp`. The endpoint is `https://<your host>/mcp`; the host comes from the app's configured URL, and the product name shown on every screen comes from `site.name` in `config/settings.yml`.

## Connecting

1. The assistant is given the `/mcp` address. Its first call is refused with a pointer to `/.well-known/oauth-protected-resource/mcp`, which names the authorization server (`/.well-known/oauth-authorization-server`).
2. The assistant registers itself at `/oauth/register` (dynamic client registration), or identifies itself with a client ID metadata document URL. There are no secrets: every client is public and must use PKCE with S256.
3. The person is sent to `/oauth/authorize`. If they are not signed in they sign in first (emailed code, two-factor, terms, profile) and come back to the same consent screen.
4. The consent screen shows the app's self-chosen name together with where it will send them, the scopes it asks for, and one tick box per organization. The assistant reaches only the organizations that were ticked.
5. The assistant exchanges the code at `/oauth/token`. Access tokens are short lived; refresh tokens rotate, and reusing an old refresh token ends the whole connection.

One consent is one connection. It lasts 90 days.

## What a connection may do

- It acts as the person, with their live role. Losing admin rights, being deactivated or removed from an organization takes effect on the next call, and adding the person back does not restore the connection's access to that organization.
- It reaches an organization only if the person ticked it, the person is an active member, the organization has not turned assistants off, and the organization is not soft-deleted.
- A banned or erased person's connections are refused (`unavailable`) or deleted.
- Enforced single sign-on does not restrict a connection. The sign-in on the way to the consent screen follows the normal browser rules.
- Scopes are the API's scopes (`User::AccessToken::SCOPES`) except `invitations:respond`, which an assistant can never hold. A call that needs a missing scope is answered with a challenge naming the scope, so the assistant can ask for a new consent.
- A connection cannot create organization tokens or other connections, and write calls are audited with the actor kind `mcp`.
- The per-IP API limit does not apply to a connection; the per-credential limit does.
- Idempotency differs for assistants: an uncertain write is never repeated or released automatically. The tool result tells the assistant to look at the state instead of retrying with a new key.

## Managing connections

- People see and end their connections under Connected apps in their account menu.
- Organization admins see the connections reaching their organization, can end each one or remove the organization from it, and can turn assistants off for the whole organization (Settings, Connected apps).
- Ending a connection revokes its grants and tokens at once. Connections nobody used are cleaned up by `Oauth::Application::PurgeJob`.

## Tools

Tools are not hand-written. `Mcp::Catalog` builds one tool per operation in `config/openapi.json` (the operation ID is the tool name) and leaves out the invitation-response operations. Every tool runs as an in-process request to the matching controller, so authorization, validation, audit trail and errors are the API's. To add a tool, add the endpoint to the API ([Adding an endpoint](api.md#adding-an-endpoint)); nothing else is needed. An operation marked `x-mcp-destructive` is advertised as destructive. A tool also publishes the shape of its result, taken from the operation's success response, so keep that schema true: the tests check every tool result against it. The tool list, and the scopes a person can grant, therefore always follow the OpenAPI document and the token scopes.

## Operating it

- `mcp_paused` (Flipper, global) answers every assistant call with `503 temporarily_unavailable`. `integrations_paused` and `integrations_blocked` apply to assistants too.
- Browsers on other sites may call `/mcp` and the OAuth endpoints with a bearer token (CORS allows any origin, never credentials). Hosts are checked by the MCP library against the app's configured host.
- Request bodies on `/mcp` and `/oauth/*` are capped by `RequestBodyLimit`.
- The consent form posts to the assistant's redirect address, so that page drops the `form-action` CSP directive. Redirect addresses that point at this app (including `www.`) are refused at registration.
- Every tool call publishes an `ActiveSupport::Notifications` event, `tool_call.mcp`, with the tool, status and client, and writes one `mcp_tool_call` line with the same three fields to the application log (`config/initializers/mcp_logging.rb`), so you can see which tools each assistant picks and which it gets wrong. `bin/log-stats` adds them up per tool and assistant. Arguments are never logged.

## Gems

`doorkeeper` is `~> 6.0`: resource indicators and client ID metadata documents are not in 5.x. `mcp` is `~> 1.13`.

## Not built

MCP App UI cards (interactive views inside the assistant) are not included. Checkout links are offered to every assistant; before listing an app in OpenAI's directory, check its rules on selling subscriptions and leave the checkout tool out (`Mcp::Catalog::EXCLUDED`) if they forbid it.
