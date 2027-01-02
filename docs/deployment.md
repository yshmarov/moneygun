# Deployment

Moneygun ships two deliberately separate deployment surfaces:

- The Hugo website serves the apex domain, such as `https://example.com`.
- The Rails application serves an application subdomain, such as `https://app.example.com`.

The Rails baseline uses [Kamal](https://kamal-deploy.org/): separate web and GoodJob roles, PostgreSQL with PgHero history, S3-compatible object storage, ClamAV upload scanning, container health checks, bounded shutdowns, registry build caching, and log rotation. The website includes an opt-in Cloudflare Pages workflow.

The checked-in values are examples. Configure them before the first deploy; `bin/doctor` lists the ones that are left, with a fix for each.

## Prerequisites

- An amd64 server reachable over SSH
- An apex domain for the website and an application subdomain whose DNS points to the Rails server
- A container registry account
- An S3-compatible bucket
- Production email delivery and application credentials

## Configuration

`config/deploy.yml` accepts these environment variables:

| Variable                  | Purpose                                               | Example                          |
| ------------------------- | ----------------------------------------------------- | -------------------------------- |
| `KAMAL_HOST`              | Server address                                        | `203.0.113.10`                   |
| `APP_HOST`                | Public application host                               | `app.example.com`                |
| `KAMAL_IMAGE`             | Registry namespace and image                          | `acme/moneygun`                  |
| `KAMAL_REGISTRY_SERVER`   | Registry host                                         | `ghcr.io`                        |
| `KAMAL_REGISTRY_USERNAME` | Registry username                                     | `acme`                           |
| `AWS_REGION`              | Object-storage region                                 | `auto` or `eu-west-1`            |
| `AWS_ENDPOINT_URL_S3`     | S3-compatible endpoint; omit for AWS when appropriate | `https://fly.storage.tigris.dev` |
| `BUCKET_NAME`             | Active Storage bucket                                 | `acme-production`                |
| `BACKUP_IMAGE`            | PostgreSQL 18 backup image                            | `acme/postgres-backup-s3:18`     |
| `BACKUP_SCHEDULE`         | Database backup cron in UTC                           | `0 3 * * *`                      |
| `BACKUP_KEEP_DAYS`        | Dumps retained by the backup container                | `21`                             |
| `BACKUP_BUCKET_NAME`      | Backup bucket; defaults to `BUCKET_NAME`              | `acme-backups`                   |
| `BACKUP_S3_PREFIX`        | Backup object prefix                                  | `backups/postgres`               |
| `BACKUP_S3_ENDPOINT`      | Backup endpoint; defaults to Active Storage endpoint  | `https://s3.example.com`         |

The following values are secrets and are read by `.kamal/secrets`:

```bash
export KAMAL_REGISTRY_PASSWORD=...
export RAILS_MASTER_KEY=...
export POSTGRES_PASSWORD=...
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export BACKUP_ENCRYPTION_KEY=...
export UPTIME_MONITOR_TOKEN=... # optional, see Watching production
```

The secrets may also live in `.env`. The values in the table above may not: Kamal reads `config/deploy.yml` with exported variables only, so run `set -a; . ./.env; set +a` first if you keep them there.

When `RAILS_MASTER_KEY` is not exported, local deploys fall back to `config/master.key`. Never commit that file. Keep the master key and database password in a password manager; losing either can make production data unrecoverable.

Production database sessions cancel any query that runs longer than 15 seconds (`DB_STATEMENT_TIMEOUT`), so a runaway query cannot hold a Puma thread and a connection indefinitely. Migrations set their own limits through Strong Migrations; for a long one-off task open `bin/production shell` and run it with the limit lifted: `DB_STATEMENT_TIMEOUT=0 bin/rails some:task`. The connection pool (`DB_POOL`, default 50) is a ceiling, not a match for the thread count: connections open on demand, and GoodJob and Solid Cable hold some beyond the request threads. Prepared statements stay on because the app talks to its own PostgreSQL accessory with no pooler in between; if you put PgBouncer in transaction mode in front of it, set `prepared_statements: false` in `config/database.yml`.

Production never emails reserved test domains (`example.com`, `.test`, `.invalid`, `.localhost`, and the other RFC 2606 / 6761 names): `ReservedDomainInterceptor` drops those recipients before the SMTP provider sees them, so seeded or demo users cannot bounce mail and hurt the sending domain's reputation. Development and test are unaffected.

Production boot validates `HOST` and `DATABASE_URL`, plus the S3 credentials and bucket when `ACTIVE_STORAGE_SERVICE=s3`. A missing value stops the process immediately instead of surfacing as a delayed runtime error.

## First deploy

Run the complete local gate, then provision the host:

```bash
bin/ci
bin/kamal config
bin/kamal setup
```

`kamal setup` installs Docker, starts the PostgreSQL accessory, builds the image, prepares the database through `bin/docker-entrypoint`, and boots the web and worker roles. Subsequent releases use:

```bash
bin/ci
bin/kamal deploy
```

### Docker Hub

The GitHub workflows and the image build pull nothing from Docker Hub, so an outage there cannot block CI or a deploy. Ruby (in the `Dockerfile`) and the CI test PostgreSQL come from Amazon's public copy of the official images, `public.ecr.aws/docker/library/...`. BuildKit comes from `mirror.gcr.io`, which is only a cache of Docker Hub: no official copy elsewhere was found. The deploy workflow creates a builder named `kamal-local-docker-container` that uses it, because Kamal reuses a builder with that name and has no setting for the BuildKit image.

Still on Docker Hub: the `postgres` accessory image and the default `BACKUP_IMAGE`. A normal deploy does not pull them, but booting an accessory on a fresh host does. To drop that dependency, publish the backup image (sources in `.docker/postgres-backup/`) to your own registry and set `BACKUP_IMAGE` to it. A local `kamal deploy` reuses your machine's existing builder; if it has none, Kamal creates one from Docker Hub unless you first run the `docker buildx create` command from `.github/workflows/deploy.yml`.

None of this was run against a real registry or host from the repository's tests: image tags were checked against the public registry APIs only.

The web role never runs cron. The GoodJob role owns scheduled work and exposes a database-connected health endpoint on port 7001, so a worker that cannot reach PostgreSQL is not considered healthy.

The worker also owns the persistent `clamav_signatures` volume. It seeds missing virus definitions at boot and refreshes them daily. File-serving controllers fail closed while a protected upload is pending or failed; keep the dedicated `virus_scan` queue and do not remove the signature volume without replacing that scanner contract. PgHero query collection depends on the PostgreSQL accessory's `shared_preload_libraries=pg_stat_statements` command. A daily job deletes PgHero query stats older than 14 days and space stats older than 90, so the history tables stay bounded.

## GitHub deployment

`.github/workflows/deploy.yml` can deploy manually from Actions. Automatic deployment is deliberately opt-in: set the repository variable `KAMAL_DEPLOY_ENABLED` to `true`. Once enabled, a successful `CI` run for a push to `main` starts deployment; failed or draft CI never does.

Create a `production` environment and configure:

Repository or environment secrets:

- `KAMAL_HOST`
- `SSH_PRIVATE_KEY`
- `SSH_KNOWN_HOSTS`
- `KAMAL_REGISTRY_PASSWORD`
- `RAILS_MASTER_KEY`
- `POSTGRES_PASSWORD`
- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `BACKUP_ENCRYPTION_KEY`

Repository or environment variables:

- `APP_HOST`
- `KAMAL_IMAGE`
- `KAMAL_REGISTRY_USERNAME`
- `KAMAL_REGISTRY_SERVER` (defaults to `ghcr.io`)
- `AWS_REGION` (defaults to `auto`)
- `AWS_ENDPOINT_URL_S3` (optional)
- `BUCKET_NAME`
- `BACKUP_BUCKET_NAME` (optional; defaults to `BUCKET_NAME`)

Optional workflow secrets:

- `UPTIME_MONITOR_TOKEN` turns on `/health` for an uptime monitor (see [Watching production](#watching-production)).
- `DEPLOY_FAILURE_WEBHOOK_URL` receives a small JSON notification when deployment fails.
- `GHCR_PRUNE_TOKEN` is required only when registry pruning is enabled; use a narrowly scoped package token owned by the same account as the package.

Store the exact host key in `SSH_KNOWN_HOSTS`; do not replace host verification with `StrictHostKeyChecking=no`. The workflow refuses an outdated revision when a newer commit has reached `main`.

### Website deployment

Customize `website/hugo.yaml` first. The production values must describe the same split as Rails: the Hugo `baseURL` is the apex website and `params.app_url` points to the Rails subdomain.

`.github/workflows/deploy-website.yml` publishes `website/public` to Cloudflare Pages when files under `website/` reach `main`. It is opt-in; configure the following before setting `WEBSITE_DEPLOY_ENABLED=true`:

Secrets:

- `CLOUDFLARE_API_TOKEN` with Account > Cloudflare Pages > Edit, and Account > D1 > Edit as well once [website analytics](analytics.md) are set up
- `CLOUDFLARE_ACCOUNT_ID`

Variables:

- `WEBSITE_URL`, for example `https://example.com`
- `CLOUDFLARE_PAGES_PROJECT`

Optional variable `ANALYTICS_D1_DATABASE_ID`: set it when the website uses its own [analytics](analytics.md). The workflow then applies the D1 migrations in `scripts/analytics/migrations/` before each deploy. When `params.analytics.enabled` is true, its smoke test also checks `/p/s.js` and `/p/e`. The API token then also needs the D1 Edit permission. Creating the D1 database and binding it to the Pages project as `ANALYTICS` are manual steps, described in the analytics guide.

Attach the apex domain to that Pages project and configure DNS in Cloudflare. The workflow injects `WEBSITE_URL` as Hugo's `baseURL`; the application origin remains the checked-in `params.app_url`. It then deploys and checks `/`, `/robots.txt`, and `/sitemap.xml`. Website-only commits do not start a Kamal deployment.

## Operations

```bash
bin/kamal details
bin/kamal logs
bin/kamal logs -r job
bin/kamal accessory logs db

bin/production console                  # Rails console
bin/production dbc                      # database console
bin/production shell                    # Bash
bin/production rails some:task          # any bin/rails command, once
CONSOLE_REASON="Check the queue" bin/production rails runner 'puts GoodJob::Job.count'
```

`bin/production` starts a temporary container with the web role's own resource limits instead of reusing the serving container. It runs the release that is serving now, which after a rollback is not the latest image, and it holds the deploy lock, so no deploy or second diagnostic runs beside it. If the command fails, the lock stays: check that no container is left, then run `bin/kamal lock release`. A Rails process booted inside the live web container shares its memory limit with Puma and can get a worker OOM-killed, so never run consoles, runners or rake tasks with `--reuse` or `docker exec` there. The Kamal aliases `console`, `shell` and `dbc` still work, but use the latest image and take no lock. Lightweight inspection that does not boot Rails (logs, process lists, cgroup counters) is fine.

**The production console and runner are recorded.** The console asks for your name and a reason and keeps every command. A runner takes the reason from `CONSOLE_REASON`, refuses to start without one, and keeps the code you ran. Platform admins review both at `/console_audits`; records are deleted after a year. Keep secrets and customer data out of the reason and the code. `shell`, `dbc` and other Rails commands are not recorded.

The console shows encrypted attributes as ciphertext until you type `decrypt!`, which asks why. A runner reads them normally, except for AI agents: `bin/production` recognizes Claude Code and Codex, and for them reading an encrypted attribute raises `AgentRunner::Blocked`. Any other agent should set `CONSOLE_USER="agent:<name>"` to get the same limit. This stops accidents, not someone determined: raw SQL still returns the stored values, and what is not encrypted stays readable.

The web container's default limit is 1536 MB (`WEB_MEMORY`): each Puma worker can creep to about 550 MB over a day, and a 1 GB cap killed workers whenever a container outlived roughly 15 hours. `MALLOC_CONF` trims jemalloc arenas to slow that creep, and `VIPS_CONCURRENCY=1` keeps libvips to one thread, because it sizes its pool from the host's cores and ignores Docker's CPU quota. Check the sum of the role limits against the host's RAM before raising either.

Container logs go to the host's systemd journal (`logging.driver: journald`), so they outlive a container that Kamal prunes; json-file logs lived only as long as their container, which on a busy day is a few hours. Cap the journal on the host so it keeps 30 days and cannot fill the disk, then deploy:

```ini
# /etc/systemd/journald.conf.d/50-moneygun.conf
[Journal]
Storage=persistent
SystemMaxUse=4G
MaxRetentionSec=30day
```

Run `systemctl restart systemd-journald` after writing it. The cap covers host logs too. Accessories adopt the new driver only when rebooted (`bin/kamal accessory reboot <name>`). `bin/kamal logs` and `docker logs` keep working; for a container that is gone use `bin/kamal server exec --primary "journalctl -o cat CONTAINER_NAME=<name> --since '<time>'"`. State the 30-day ceiling in your privacy notice if you retain request logs. kamal-proxy keeps its own short json-file log, because it holds client IP addresses.

The admin gate exposes GoodJob at `/jobs`, PgHero at `/pghero`, feature flags at `/feature_flags`, recorded errors at `/errors`, and Allgood at `/healthcheck`. Allgood bounds every probe with a timeout and logs a failing check's reason (`Health check failed: <name>: <message>`) to the server log. It measures memory against the web container's cgroup limit, not the host's RAM, and gives the storage probe no `run:` rate limit, because Allgood caches a failure for the whole rate-limit window and one slow response would otherwise read as an hour-long outage. After deployment, run the non-mutating HTTP smoke test:

```bash
bin/smoke https://app.example.com
```

The container entrypoint runs `db:prepare` before the web process starts, so normal deployments do not need a separate migration command.

## Watching production

Four things tell you when production is unwell. Each covers what the others cannot see. The first two email `site.operator_email` in `config/settings.yml`, or `site.email` while that is blank.

| Watches                                        | Tells you through                | Needs                                 |
| ---------------------------------------------- | -------------------------------- | ------------------------------------- |
| Errors in requests, jobs and browsers          | Email, and the list at `/errors` | Nothing                               |
| Whether the uptime monitor still runs          | Email                            | An uptime monitor calling `/health`   |
| Whether the application answers and is healthy | Your uptime monitor              | `UPTIME_MONITOR_TOKEN` and a monitor  |
| The host under the containers                  | Webhook or email from the host   | `bin/server-health-install`, run once |

No outside supplier monitors the application: Moneygun no longer ships AppSignal or any other APM. What it answers instead:

| Question                                 | Where to look                                                                       |
| ---------------------------------------- | ----------------------------------------------------------------------------------- |
| Is it up?                                | Your uptime monitor calling `/health`                                               |
| What failed?                             | `/errors`, and `bin/server-health-alert` for a 500 the error store could not record |
| What is slow?                            | `bin/log-stats` for endpoints, `/pghero` for queries                                |
| Did every scheduled job run?             | The "Scheduled jobs ran when they were due" check in `/health`                      |
| Did a page's JavaScript fail?            | `/errors`, class `BrowserError`                                                     |
| Did someone get, or use, platform admin? | An email to the operator, for every grant and every admin sign-in                   |
| How did memory, load and disk develop?   | `journalctl -t container-memory` and `journalctl -t host-usage` on the host         |

### Logs and numbers

Production logs go to the host journal for 30 days (see Logging above). `bin/log-stats` reads them over SSH and prints requests, 5xx answers, the median, the 95th percentile and the slowest time for each endpoint. Below that it counts the tool calls of AI assistants, and how many failed. The host does the counting, so only totals leave it, never a path or an error message:

```bash
bin/log-stats                 # the last 7 days, the 30 slowest endpoints by p95
bin/log-stats "24 hours ago" 50
```

It connects to `KAMAL_HOST` as `SSH_USER` (default `root`), and nothing is installed or booted on the host.

Other numbers are single log lines, each with fixed fields and no endpoint, organization or exception message:

| Find lines with                  | What they hold                                                            |
| -------------------------------- | ------------------------------------------------------------------------- |
| `webhook_attempt`                | One line per webhook send: result, reason, attempt, duration, queue delay |
| `mcp_tool_call`                  | One line per assistant tool call: tool, status, client                    |
| `journalctl -t container-memory` | Memory of every container and Puma worker, every 5 minutes                |
| `journalctl -t host-usage`       | Load, disk, available memory and swap of the host, every 5 minutes        |

An app that wants metrics in a monitoring service can subscribe to the `deliver.webhooks` and `tool_call.mcp` notifications, as `config/initializers/webhooks.rb` and `config/initializers/mcp_logging.rb` do.

### Slow pages

`/pulse` ([Rails Pulse](https://railspulse.com)) shows how fast each route and SQL query answers, from timings kept in the application's own database. Slow requests are stored with the queries they ran, and 5% of the rest. Routes are stored as patterns (`/organizations/:id`) and queries without their values. Numbers appear after the hourly summary job, and requests are deleted after 30 days. Settings are in `config/initializers/rails_pulse.rb`.

### Errors

Every error that reaches `Rails.error` is stored in the application's own database and listed at `/errors` for administrators. A new error, or one that returns after you resolved it, sends an email with its class and a link. The email leaves out the message, because messages can quote customer data, and at most 20 are sent an hour. Emails go out in production only.

Errors are deleted after 30 days. Messages and backtraces are stored as they are, so treat `/errors` like any other page with personal data. Errors from webhook delivery are not stored, because receiver URLs can hold credentials: `config/initializers/solid_errors.rb` tells Solid Errors to ignore the `integration_delivery` namespace, and an error tracker you add should do likewise. An error caused by the database being down cannot be stored either: the uptime monitor covers that, and so does the host check, which reports any page that answered 500.

JavaScript errors are stored here too, as `BrowserError`. `app/javascript/error_reporter.js` is a small classic script, loaded before the import map, that posts uncaught errors, unhandled promise rejections, a Turbo frame the response did not contain, and a page whose JavaScript never started, to `/browser-errors`. Only the error's name, its places in the app's own assets and the page (controller and action, such as `sessions#new`) are kept. The message and the page address never leave the browser, because either can quote what is on the page. The IP address and browser version are not stored. Errors from outside the app's own files, such as a browser extension's, are dropped, and so are those from a tab opened before the last deploy. At most 60 an hour are kept, 10 per visitor. Stimulus writes to the browser console, not to the page, when a controller file fails to load, so that case is not recorded.

Two other things email the operator, because they are the ones to know about at once: a user being granted platform admin access (with who granted it), and a platform admin signing in (with the device, and a link to end that session). They are not rate limited.

Solid Errors 0.11 also records the message an error was raised with, in each occurrence's context. The email still never quotes it. It can serve the list as JSON when `SOLIDERRORS_API_KEY` is set; it is off otherwise, and as the engine is mounted behind the admin gate it would still need an admin session.

### Uptime

`GET /health` runs every check in `config/allgood.rb` and answers `200` or `503` with the names of the failing checks, never their details. Set `UPTIME_MONITOR_TOKEN` to a long random value (`openssl rand -hex 32`) and have a monitor outside this host call it at least every 5 minutes with the header `Authorization: Bearer <token>`. Without the token the endpoint does not exist. `/up` stays the cheap check that Kamal's proxy uses.

The checks assume everything Moneygun ships with. Remove those for services you do not use, such as ClamAV, or `/health` will never be healthy. One of them fails when a scheduled job's last due run never finished, which catches a job that stopped being scheduled, something error tracking cannot see.

Moneygun ships an optional monitor on Cloudflare that does this and serves a public status page: see [Uptime monitor and status page](uptime.md).

A monitor that stops calling looks exactly like a monitor with nothing to report. So the application watches it: after 15 minutes without a call it emails once, and once more when the calls return. It stays quiet until the first call.

### Host

`bin/server-health-alert` runs on the host from cron, every 5 minutes. It reports a disk over 80% full, low memory, swap in use, load above the number of CPUs, a missing or unhealthy container, no database backup for 36 hours (the storage is listed at most once an hour, and a failed listing alerts only when the last backup seen is that old), processes killed for lack of memory, crashes of Ruby or native code, and any page that answered 500 in the last 10 minutes (named by controller and action, never by path or message). A crashed Puma worker is replaced without a trace in the application, and a failure of the error store's own database cannot be stored, so these are the only places they show. Every run also writes the memory of each container and Puma worker, and the host's load, disk, available memory and swap, to the system log (see Logs and numbers).

```bash
bin/server-health-install
```

It installs to `root@KAMAL_HOST`; pass `user@host` for a user that can sudo without a password. Then add a webhook URL (anything that accepts `{"text": "..."}`, such as Slack) or SMTP settings to `/etc/moneygun/server-health.env` on the host, and send a test:

```bash
ssh root@HOST 'SERVER_HEALTH_ENV=/etc/moneygun/server-health.env server-health-alert --test'
```

The thresholds are in the same file. A continuing problem is announced once an hour. Run the installer again after changing the script; it keeps your settings. Without a webhook or SMTP, alerts only reach the host's system log.

### Keeping or adding an APM

Moneygun used to ship [AppSignal](https://www.appsignal.com/) and dropped it, so an app that merges `moneygun/main` loses these. To keep it, or to use another APM, add back:

- the gem, `gem "appsignal"`, and `bundle install`;
- `config/appsignal.rb`, from the [AppSignal Ruby configuration docs](https://docs.appsignal.com/ruby/configuration/options.html). Keep `integration_delivery` in `config.ignore_namespaces`, because webhook receiver URLs can carry credentials, and call `Appsignal.set_namespace("integration_delivery")` in the `before_perform` block of `config/initializers/webhooks.rb` next to the `Rails.error.set_context` line. Set `config.send_session_data = false`;
- `plugin :appsignal` in `config/puma.rb`;
- the push key as a Kamal secret: `APPSIGNAL_PUSH_API_KEY=$(.kamal/dotenv APPSIGNAL_PUSH_API_KEY)` in `.kamal/secrets`, the same name under `env.secret` in `config/deploy.yml`, and as a secret in `.github/workflows/deploy.yml`. Keep it out of Rails credentials, or every local production boot reports to the production app;
- optionally, a `check "AppSignal error reporting is active"` in `config/allgood.rb`, and a deploy marker in `.kamal/hooks/post-deploy` (AppSignal's [markers API](https://docs.appsignal.com/api/markers.html)).

Its error reports then run beside `/errors` rather than replacing it. Nothing else in Moneygun refers to it: webhook sends and tool calls are published as `deliver.webhooks` and `tool_call.mcp` notifications, which your own initializer can turn into metrics. Tell the people whose data it receives, and add it to your list of subprocessors, before you switch it on.

## Backups and recovery

The `db_backup` accessory creates nightly PostgreSQL custom-format dumps in S3-compatible object storage and retains 21 days by default. The PostgreSQL accessory volume and object-storage bucket remain persistent, but persistence alone is not a backup.

Moneygun also codifies an independent bucket lifecycle in `config/backup_lifecycle.json`. It expires current database dumps after 21 days, noncurrent backup versions after another 7 days, other noncurrent versions after 30 days, and abandoned multipart uploads after 7 days. Review those defaults for your provider and compliance requirements, then explicitly apply them:

```bash
bin/backup-lifecycle check
bin/backup-lifecycle apply
```

`apply` refuses to erase lifecycle rules that are not represented in the checked-in configuration and verifies the provider's read-back after changing it.

Run a restore drill with:

```bash
bin/backup-restore-test
bin/backup-restore-test optional-specific-dump.dump
```

The drill downloads a dump through the backup container, restores it into an isolated PostgreSQL 18 container and volume on the application host, compares its table set and row counts with the live database, and cleans up the scratch resources. It never writes to production. Set `BACKUP_RESTORE_ENABLED=true` to enable the monthly GitHub workflow; it checks lifecycle drift before restoring the latest dump.

Object-storage versioning, encryption, and access boundaries are provider responsibilities. Verify them separately before treating the deployment as production-ready.

## Maintenance workflows

- `infrastructure-scan.yml` builds the production image monthly and fails on fixed high or critical image/configuration findings.
- `prune-registry.yml` is disabled until `GHCR_PRUNE_ENABLED=true`. Scheduled runs preserve the newest 20 tagged application releases and all child manifests they reference. Manual runs default to dry-run. Configure `GHCR_PACKAGE_NAME` and `GHCR_CACHE_PACKAGE_NAME` when package names differ from repository defaults.
- `dependabot-auto-merge.yml` merges a Dependabot pull request, major updates included, once every check it started is green.

These workflows are operational controls, not substitutes for watching the error list, GitHub Actions, backup age, disk consumption, and the actual provider dashboards.

## Production checklist

1. `bin/ci` passes on the exact revision being deployed.
2. Apex DNS and the website deployment's `WEBSITE_URL` agree; application-subdomain DNS and `APP_HOST` agree.
3. Registry, SSH, Rails, PostgreSQL, and object-storage secrets are present.
4. Production email delivery is working; passwordless authentication depends on it.
5. If billing is enabled, the Stripe live keys are configured and `bin/rails stripe:setup` has run in live mode.
6. Object storage permits the application credentials to read, write, and delete only the intended bucket.
7. Database and object-storage restore drills have succeeded, and `bin/backup-lifecycle check` reports no drift.
8. `website/bin/smoke https://example.com`, `bin/smoke https://app.example.com`, the web role, the job role, ClamAV freshness, and a real email sign-in are healthy after deployment.
9. A test error from the production environment appears at `/errors` and in the operator's inbox.
10. An uptime monitor calls `/health`, and `server-health-alert --test` on the host delivers.
