# Getting Started

## Prerequisites

- Ruby 4.1.0
- PostgreSQL
- Node.js 26
- Hugo Extended 0.160+
- Stripe CLI (for webhook testing)

## Installation

### 1. Clone the Repository

```bash
git clone git@github.com:yshmarov/moneygun.git your_project_name
cd your_project_name

# Set up your own remote
git remote rename origin moneygun
git remote add origin https://github.com/your-account/your-repo.git
git push -u origin main
```

### 2. Run Setup

```bash
bin/setup
```

This installs dependencies, creates the database, and loads the schema.

### 3. Configure Credentials

```bash
rails credentials:edit
```

Add your API keys:

```yaml
stripe:
  public_key: pk_test_...
  private_key: sk_test_...
  signing_secret:
    - whsec_...
```

For environment-specific credentials:

```bash
EDITOR="code --wait" rails credentials:edit --environment=development
```

### 4. Start Development Server

```bash
bin/dev
```

This starts:

- Rails server
- Hugo website server
- CSS build watcher
- Stripe webhook listener
- Background job processor

Visit the website at http://localhost:4000 and the Rails application at http://localhost:3000.

Moneygun reserves the apex domain for the website and deploys Rails to an application subdomain. In production, set `APP_HOST=app.example.com`; customize the matching `baseURL` and `params.app_url` defaults in `website/hugo.yaml` before deployment.

Authentication requires working email delivery in production. Development shows generated codes in the response UI. Active Record encryption derives its keys from `SECRET_KEY_BASE`, so that secret must be stable across deployments.

## See what is left to configure

```bash
bin/doctor        # for people
bin/doctor --json # for scripts and coding agents
```

It lists every placeholder and missing key, with a fix for each. It judges your app as production would see it, and does not start Rails, use the database or go online. Secret values are never printed.

| Severity      | Meaning                                                                                      |
| ------------- | -------------------------------------------------------------------------------------------- |
| `required`    | Production would not work, or would send people to someone else. The command exits with `1`. |
| `recommended` | Production works, but still shows the template's name, plans or addresses.                   |
| `optional`    | A service you may not need, such as the uptime check.                                        |

Each finding in the JSON has an `id`, `severity`, `title`, `detail`, `fix`, `files` and `docs`. Secrets that exist only in GitHub Actions are reported as missing, because the command cannot see them.

## Database

```bash
# Run migrations
rails db:migrate

# Seed sample data
rails db:seed

# Create the plans in Stripe (test mode)
rails stripe:setup

# Reset database
rails db:reset
```

## Next Steps

- [Stripe Integration](stripe-integration.md) - Set up payments
- [Architecture](architecture.md) - Understand the codebase
- [Authentication](authentication.md) - Configure passwordless auth and MFA
- [Enterprise identity](enterprise-identity.md) - Configure SAML and SCIM
- [Development](development.md) - Testing and linting
- [Deployment](deployment.md) - Deploy to production
