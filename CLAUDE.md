# CLAUDE.md

Instructions for AI coding assistants (Claude Code, Cursor, Copilot, etc.)

## Project Overview

Moneygun is a Rails 8 multi-tenant SaaS boilerplate. Uses route-based multitenancy where resources are scoped under `/organizations/:id/...`.

## Commands

```bash
bin/setup                         # Initial setup
bin/dev                           # Development server
bin/doctor --json                 # What is still unconfigured, with a fix for each

bin/rails test:all                # All tests
rails test test/models/user_test.rb:42  # Specific test
bin/ci                            # Complete local verification gate

bundle exec rubocop -A            # Ruby linting
bundle exec herb analyze app       # ERB parse and compile check
bin/herb-lint app                 # ERB lint rules (.herb.yml); bin/lint runs both
bin/lint                          # Full local quality/security gate
i18n-tasks normalize              # Sort i18n keys
```

**Production queries:** `CONSOLE_REASON="why" bin/production rails runner '...'`. It is recorded, and encrypted attributes raise `AgentRunner::Blocked` for agents: narrow the query, do not look for another way in. See `docs/deployment.md`.

**Slow page in development:** request it with `?pp=agent` (or the header `X-Rack-Mini-Profiler: agent`) before guessing. It returns the timers and grouped SQL with the calling lines as Markdown. Never add `agent_detail=high` on report pages: it prints real SQL values.

## Architecture

### Multi-tenancy

- Routes: `/organizations/:organization_id/resource/:id`
- `Current.organization` and `Current.membership` set via `Organizations::BaseController`
- Always scope queries: `Current.organization.project_management_projects` not `ProjectManagement::Project.all`

### Current Context

```ruby
Current.organization   # Current tenant
Current.membership     # User's membership in current org
Current.user           # Authenticated user
```

### Key Models

- **User**: Passwordless auth with optional TOTP and SAML SSO; can belong to multiple organizations
- **Organization**: The tenant, has subscriptions via Pay gem
- **Membership**: User-Organization join table with roles (`member`, `admin`)
- **ProjectManagement::Project**: Record of the example mini-app, with obfuscated IDs (Sqids)

### Mini-apps

A product feature lives in its own module (`ProjectManagement` is the example): `app/models/project_management/`, `app/controllers/organizations/project_management/`, `config/routes/project_management.rb`, `config/locales/project_management.*.yml`. The core must not call into it beyond the places `test/conventions_test.rb` lists. Read `docs/mini-app-pattern.md` before adding one.

### Controller Pattern

Org-scoped controllers inherit from `Organizations::BaseController`:

```ruby
class Organizations::TasksController < Organizations::BaseController
  def index
    authorize Task
    @tasks = @organization.tasks
  end
end
```

### Authorization

Pundit with membership-based policies. `pundit_user` returns `Current.membership`:

```ruby
rails g pundit:policy resource_name
```

### Resource Association

Associate org-scoped resources with `membership`, not `user`:

```ruby
class Task < ApplicationRecord
  belongs_to :organization
  belongs_to :membership
end
```

### Routes

Split into `config/routes/`:

- `users.rb` - User account routes
- `organizations.rb` - Org-scoped resources
- `project_management.rb` - The example mini-app, drawn inside an organization
- `admin.rb` - Avo admin panel routes (`docs/admin-panel.md`: must work with and without the paid add-ons)
- `sso.rb` - SAML routes
- `scim.rb` - SCIM API routes

### Payments

Stripe via Pay gem. Plans in `config/settings.yml`, created in Stripe by `bin/rails stripe:setup`. Webhook: `/pay/webhooks/stripe`

Use `before_action :require_subscription` for paywalled features.

### Frontend

- Tailwind CSS 4 + daisyUI 5
- Hotwire (Turbo + Stimulus)
- ViewComponent

## Conventions

- Thin controllers, rich models
- Always use `Current` context
- Never query without organization scope
- Use `ObfuscatesId` concern for public-facing IDs

## Git Workflow

- **Never commit directly to main/master** - always create a feature branch
- **Always create a PR** for changes
- **Do not merge PRs yourself** - wait for the user to review and merge
- **Ship by merging the PR on GitHub.** Production deploys from `main` through the Deploy workflow. A manual `kamal deploy` runs only from a clean checkout of pushed `origin/main`, never from a working tree with unpushed or uncommitted changes

## AI Learnings

### Pundit Authorization

- To enforce authorization on all actions: `after_action :verify_authorized` in base controller
- To skip verification for specific controllers: `skip_after_action :verify_authorized`
- Do NOT use `skip_verify_authorized` or `skip_authorization` at the class level - these don't exist
- The `authorize` method must be called inside each action, or via a `before_action` callback

### Authentication and identity

- Authentication is passwordless; do not add Devise password or consumer OAuth code.
- Apply `require_sudo` to sensitive account, ownership, and identity-provider changes.
- A tenant IdP must never silently adopt a pre-existing global User; use invitations for consent.
- Signed Active Storage URLs still require record-level authorization.

### Organization Membership Checks

- Use `memberships.exists?(user: user)` instead of `users.include?(user)` for efficiency
- The latter loads all users into memory; the former uses SQL EXISTS

### Markdown Sanitization

- When using Redcarpet with `filter_html: false`, always wrap output with Rails `sanitize`
- Safe tags for content with embeds: `%w[p h1 h2 h3 h4 h5 h6 ul ol li a code pre blockquote strong em img iframe div span br hr table thead tbody tr th td]`
- Safe attributes: `%w[href src alt title class id width height frameborder allowfullscreen]`
