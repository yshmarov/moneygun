# Moneygun Documentation

## Learning Path

### 1. Get Running

- **[Getting Started](getting-started.md)** - Installation, credentials, and first boot

### 2. Understand the Architecture

- **[Architecture](architecture.md)** - Multi-tenancy, models, Current context, controller patterns
- **[Authentication](authentication.md)** - Passwordless sessions, MFA, and step-up authentication
- **[Security](security.md)** - Audit logs, tenant isolation, and protected files
- **[Enterprise identity](enterprise-identity.md)** - SAML SSO and SCIM provisioning
- **[API](api.md)** - Personal and organization tokens, scopes, JSON endpoints, errors, pagination and idempotency, and outgoing webhooks
- **[AI assistants (MCP)](mcp.md)** - OAuth consent, the `/mcp` endpoint, connections, and how tools follow the API

### 3. Build Features

- **[Development](development.md)** - Adding resources, testing, coding conventions
- **[Mini-app pattern](mini-app-pattern.md)** - How a product feature is built as a removable module, and how to remove the example
- **[Admin panel](admin-panel.md)** - Avo with or without a paid licence, the internal tools, and the admin MCP server
- **[Stripe Integration](stripe-integration.md)** - Payments, subscriptions, and paywalls

### 4. Ship It

- **[Deployment](deployment.md)** - Production deployment with Kamal
- **[Uptime monitor and status page](uptime.md)** - Optional Cloudflare Worker that watches the app from outside and serves a public status page
- **[Cloudflared](cloudflared.md)** - Tunnel setup for webhook testing
- **[Website analytics](analytics.md)** - Cookie-free visit statistics for the website in Cloudflare D1, and how to query them

### 5. Keep It Clean

- **[Linting](linting.md)** - RuboCop, erb_lint, Prettier
- **[Syncing](syncing.md)** - Keeping your fork up to date
