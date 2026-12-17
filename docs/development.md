# Development Guide

## Commands

### Server

```bash
bin/dev    # Start Rails, Hugo, CSS, Stripe, and jobs
```

### Testing

```bash
rails test           # Run unit/integration tests
rails test:system    # Run system tests
rails test:all       # Run all tests
bin/lint             # Run all code, security, i18n, and dependency checks
```

Run specific tests:

```bash
rails test test/models/user_test.rb      # Single file
rails test test/models/user_test.rb:42   # Specific line
```

### Database

```bash
rails db:migrate    # Run migrations
rails db:rollback   # Rollback last migration
rails db:seed       # Seed data
rails db:reset      # Drop, create, migrate, seed
```

## Code Quality

### Linting

```bash
# Ruby
bundle exec rubocop        # Check
bundle exec rubocop -A     # Auto-fix

# ERB templates
bundle exec herb analyze app   # Parse and compile check
bin/herb-lint app              # Lint rules, configured in .herb.yml

# i18n keys
i18n-tasks normalize       # Sort alphabetically
```

See [Linting](linting.md) for detailed configuration.

### Formatting

```bash
npx prettier --check .     # Check formatting
npx prettier --write .     # Auto-format
```

## Adding Features

### New Organization-Scoped Resource

1. **Create the model and migration:**

   ```ruby
   class Task < ApplicationRecord
     belongs_to :organization
     belongs_to :membership
   end
   ```

2. **Add the route** in `config/routes/organizations.rb`:

   ```ruby
   resources :tasks
   ```

3. **Create the controller** inheriting from `Organizations::BaseController`:

   ```ruby
   class Organizations::TasksController < Organizations::BaseController
     def index
       authorize Task
       @tasks = @organization.tasks
     end
   end
   ```

4. **Add Pundit policy:**

   ```bash
   rails g pundit:policy task
   ```

5. **Define file access and audit events** where the module owns attachments or consequential actions.

6. **Write tenant-boundary and behavior tests**

### Subscription-Protected Feature

Add `before_action :require_subscription` to the controller:

```ruby
class Organizations::PremiumController < Organizations::BaseController
  before_action :require_subscription
end
```

## Coding Conventions

- **Thin controllers, rich models** - Business logic belongs in models
- **Use Current context** - Access `Current.organization`, `Current.membership`
- **Scope to organization** - Never query resources without organization scope
- **Pundit uses membership** - `pundit_user` returns `Current.membership`
- **Obfuscated IDs** - Use `ObfuscatesId` concern for public-facing resources
- **Membership ownership** - Validate `membership` with `same_organization`
- **File access is explicit** - Implement `active_storage_accessible_to?`
- **Audit actions are namespaced** - For example, `invoice.sent`
- **Submit buttons are `<button>`s** - `form.button "Save"` in `form_with`, `f.button :button, "Save"` in `simple_form_for`; never `f.submit` or `f.button :submit`, which render an `<input>`. While a Turbo form submits, Turbo disables the clicked button and `application.css` shows a spinner in it, which an `<input>` can't hold. `test/conventions_test.rb` enforces this
- **Forms follow one shape** - Label, then hint, then field, then error, wired together with `aria-describedby` (`lib/components/aria_describedby_component.rb`). Radio and checkbox groups are a fieldset with a legend, on/off toggles are `role="switch"`, and an invalid field is outlined in red. Field borders are 50% of the text colour (3:1). Use daisyUI 5 classes (no `form-control`, `label-text`, `*-bordered`)
- **Stacks use `flex flex-col gap-*`**, not `space-y-*`, so hidden or empty children add no margin
- **Empty states** - `empty_state icon: "svg/bell.svg"` (icon required); **avatars** - `avatar_tag`; pickers and dates follow the page language

## CI/CD

GitHub Actions runs on every push and pull request that changes more than documentation, the website, or agent instructions (those paths are filtered out in `.github/workflows/ci.yml`; the website has its own `ci-website.yml`):

- RuboCop (Ruby linting)
- Herb (ERB linting)
- Brakeman and dependency audits
- Test suite

A push to `main` skips the suite when the merged pull request already passed it on the same tree (`.github/scripts/already-tested`); the run still ends green so Deploy proceeds. Any failed lookup runs the full suite.

All checks must pass before merging.
