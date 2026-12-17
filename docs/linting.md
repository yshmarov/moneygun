# Linting and audits

`bin/lint` is the single source of truth for checks that do not need a database:

```bash
bin/lint
bin/lint --fix
```

It runs:

- RuboCop for Ruby style and correctness
- Prettier 3.9.6 for formatting
- Brakeman for Rails security analysis
- Herb for ERB analysis (`herb analyze`) and its lint rules (`bin/herb-lint`)
- i18n-tasks for missing, invalid, and unnormalized translations
- bundler-audit for vulnerable Ruby dependencies
- importmap audit for vulnerable JavaScript dependencies

`--fix` applies RuboCop autocorrections, Prettier formatting, and i18n normalization. Security and dependency checks remain read-only.

Configuration lives in `.rubocop.yml`, `.herb.yml`, `.prettierrc`, `.prettierignore`, and `config/i18n-tasks.yml`. Prettier is pinned in `bin/lint`; an unpinned `npx prettier` may produce different output as new releases appear.

The Herb linter ships on npm, not as a gem. `bin/herb-lint` runs it at the version of the `herb` gem in `Gemfile.lock`, so both use the same parser; `bin/lint`, the pre-commit hook and CI all call it. It fails the build on warnings and errors, such as a missing `alt`, a link without a real `href`, an invalid ARIA attribute, an input without `autocomplete`, or an instance variable inside a partial (pass a local instead). To silence one offense that is deliberate, add `<%# herb:disable rule-name %>` on that line with a comment saying why. Two rules are off in `.herb.yml` because they fight Rails conventions; the reason is next to each.

## Before each commit

`bin/setup` installs a [Lefthook](https://lefthook.dev) pre-commit hook. It runs RuboCop on the staged Ruby files and Herb (the parse check and the lint rules) when an ERB file is staged, and stops the commit if either finds a problem. It changes no files. It is a quick first check; `bin/lint` and hosted CI still run everything.

- If you already have a checkout, run `bundle exec lefthook install` once. Git worktrees share the hook of their main checkout.
- To commit without it, use `git commit --no-verify` or set `LEFTHOOK=0`.
- To change it for yourself only, add a `lefthook-local.yml`. Git ignores that file.

The hook is defined in `lefthook.yml`.

## Full verification

Run the same application gate used by maintainers before proposing a change:

```bash
bin/ci
```

This prepares the app, runs `bin/lint`, checks eager loading and the database schema, then runs unit, system, and seed tests. Hosted CI runs lint and the tests in one job, because a second runner repeats the checkout and Ruby setup, and runs lint checks concurrently. It additionally scans the pushed commit range for leaked secrets.

The local gate also runs `bin/gitleaks-audit`. Install Gitleaks before the first full run (`brew install gitleaks` on macOS, or use the installation method documented by Gitleaks for your platform). The script scans tracked and nonignored untracked files plus `origin/main..HEAD`, so a secret cannot hide in an uncommitted file that ordinary history-only scanning would miss.

The daily dependency-audit workflow reruns advisory scans even when the repository has had no new commits. Dependabot proposes weekly Bundler and GitHub Actions updates.
