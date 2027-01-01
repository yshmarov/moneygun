# Keeping an application built on Moneygun current

Moneygun is a reusable Rails SaaS foundation that keeps changing. This is how an application started from it takes in later updates.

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
