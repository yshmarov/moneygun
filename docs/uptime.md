# Uptime monitor and status page

An opt-in Cloudflare Worker in `scripts/uptime/` that watches your application from outside your own host, so it keeps reporting when that host is down. It also serves a public status page, and an Atom feed of outages and planned maintenance at `/feed.atom` for people who want to follow it.

Every minute it:

- requests each page you list (by default the home page and the sign-in page) and records the status code and response time;
- every five minutes calls the application's `GET /health` with `Authorization: Bearer $UPTIME_MONITOR_TOKEN` and records only the names of failing checks;
- alerts after two failures in a row, and again on recovery, through a webhook and/or email.

The public page shows the current state, 90 days of daily bars (amber while a day's downtime is within your target, red beyond it), a day of response times, past outages, and planned maintenance. `/health` results never appear on it. The page sends a strict Content-Security-Policy and no script, and caches itself for a minute, so a busy page costs one database read a minute.

The application watches the monitor in turn: it emails the operator if `/health` has not been called for 15 minutes ([Watching production](deployment.md#watching-production)).

It is optional. Without it nothing in the Rails app changes.

## Why Wrangler and `wrangler.jsonc`

The monitor uses the stable `wrangler` CLI and a plain `wrangler.jsonc`, pinned in `scripts/uptime/package-lock.json`. That is the path Cloudflare documents for every Worker and D1 database, the website workflow already uses `cloudflare/wrangler-action`, and a configuration file with comments is easier to review than generated output.

## Set it up

You need a Cloudflare account, the domain you want the status page on in that account's DNS (for example `status.example.com` under a zone you manage there), and Node 26 locally. Run everything in `scripts/uptime/`.

1. **Install and test.**

   ```bash
   cd scripts/uptime
   npm ci
   npm test
   npm run typecheck
   ```

2. **Create the database.** This creates a real resource in your account:

   ```bash
   npx wrangler login
   npx wrangler d1 create moneygun-uptime
   ```

   Put the `database_id` it prints in `wrangler.jsonc`. It is an identifier, not a secret.

3. **Edit `wrangler.jsonc`.** Set the Worker `name`, the `routes` pattern (your status domain), and the `vars`:

   | Setting                              | Meaning                                                                                                                                        | Default                                          |
   | ------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------ |
   | `APP_NAME`                           | Shown on the page and in alerts                                                                                                                | `Example App` in the file, `This app` if removed |
   | `BASE_URL`                           | Your application's origin, no path                                                                                                             |                                                  |
   | `PROBES`                             | One to six pages: `name` (shown publicly), `path`, optional `contains` (text the page must hold), optional `about`, optional `key` (see below) | Home page `/`, sign-in page `/session/new`       |
   | `MAINTENANCE_NOTICE_HOURS`           | Notice that keeps maintenance out of the uptime figure                                                                                         | `48`                                             |
   | `TARGET_PERCENT`                     | A day turns red above the downtime this allows                                                                                                 | `99.5` (7 minutes a day)                         |
   | `ALERT_EMAIL_TO`, `ALERT_EMAIL_FROM` | Same names as `bin/server-health-alert`; used with the email binding below                                                                     | empty                                            |

   The home page of a Moneygun app redirects to sign-in. A redirect counts as up, because the page answered; probes are not followed. Use `contains` for a check that the page really rendered, such as a form action, and choose text that is not translated.

   A page's history is stored under its `key`, which defaults to its name in lower case with hyphens. Renaming a page without a `key` starts a new history, so set `"key": "home-page"` to the old value before you rename it. Names and keys must be different, and `health` is reserved.

Every probe is one request and a few database queries a minute, and Workers limit both per run, so the list stops at six (see Cost and limits).

4. **Pick the token.** Use the same value as the application's `UPTIME_MONITOR_TOKEN` (see [Deployment](deployment.md#watching-production)). Generate one with `openssl rand -hex 32` if you have none. Without a token in the Worker it still watches your pages, but does not call `/health`.

5. **Deploy.** Either by hand:

   ```bash
   printf '{"UPTIME_MONITOR_TOKEN": "...", "ALERT_WEBHOOK_URL": "https://hooks.example.com/..."}' > secrets.json
   npm run migrate
   npm run deploy -- --secrets-file secrets.json
   rm secrets.json
   ```

   or from GitHub Actions. Add the secrets `UPTIME_CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `UPTIME_MONITOR_TOKEN` and optionally `UPTIME_ALERT_WEBHOOK_URL` to the `production` environment, commit your `wrangler.jsonc`, then set the repository variable `UPTIME_DEPLOY_ENABLED` to `true`. `.github/workflows/deploy-uptime.yml` then tests, applies the database migrations, deploys, and fetches the status page. The token has its own name so that it is not the Pages-only token of the website deploy. Give it Account > Workers Scripts > Edit and Account > D1 > Edit, plus Zone > Workers Routes > Edit for the status page's zone. Cloudflare's documentation names these permissions but doesn't map them to the deploy command, so the set hasn't been confirmed with a real deploy yet. If the deploy is refused, start from the dashboard's "Edit Cloudflare Workers" template and add D1. `scripts/uptime/check-config.mjs` refuses to deploy while the domain, `BASE_URL` or `database_id` still holds the template's example value. `.github/workflows/ci-uptime.yml` runs the tests, the type check and a dry-run build on every change under `scripts/uptime/`.

   The custom domain is attached by the deploy, and its certificate can take a few minutes. Leave the Worker off `workers.dev`: the minute-long cache only works on a custom domain.

6. **Check it.** After a few minutes the page shows data. To see the raw rows:

   ```bash
   npx wrangler d1 execute moneygun-uptime --remote --command "SELECT * FROM availability ORDER BY minute DESC LIMIT 4"
   ```

   Stop the app, or point a probe at a wrong path, to see the alert arrive. Alerts are per page: two failed minutes in a row.

## Alerts

Alerts use the settings and payload of `bin/server-health-alert`. If `ALERT_WEBHOOK_URL` is set, the Worker posts `{"text": "..."}` to it (Slack, Mattermost, and Discord's `/slack` endpoint accept that). If the webhook is unset or refuses, and email is configured, it sends an email. An alert counts as delivered when either works; one that failed is tried again the next minute.

The webhook address is a credential. Set it as a secret (`UPTIME_ALERT_WEBHOOK_URL` in Actions, or `ALERT_WEBHOOK_URL` in `secrets.json`), never in `wrangler.jsonc`.

Email uses Cloudflare's `send_email` binding and its `send()` method. It needs your sender domain onboarded to Cloudflare Email Service and, on some plans, a verified recipient. Then uncomment `send_email` in `wrangler.jsonc` and set `ALERT_EMAIL_TO` and `ALERT_EMAIL_FROM`. Email is off by default, and has not been tried against a real account; the webhook is the dependable path.

Messages name the page, status code and failing check names, for example `Example App: Sign-in page DOWN since 10:01 UTC: HTTP 502.` They never carry a token, a URL or a person.

## Announce planned maintenance

```bash
node scripts/uptime/maintenance.mjs announce 2026-12-20T03:00 2026-12-20T03:30 "Database upgrade"
node scripts/uptime/maintenance.mjs            # list
node scripts/uptime/maintenance.mjs cancel 3   # only before it starts
node scripts/uptime/maintenance.mjs --help
```

Times are UTC and the summary is public. The helpers need `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` in the environment, or `npx wrangler login`. Maintenance announced at least `MAINTENANCE_NOTICE_HOURS` ahead is shown on the page, left out of the uptime figure, and raises no alert. With less notice the page still shows it, but downtime counts and alerts are sent. To change a time, cancel and announce again. Nothing is emailed to your users; tell them yourself.

## Monthly report

```bash
node scripts/uptime/report.mjs 2026-12
```

Prints per page the minutes measured, minutes left out for announced maintenance, coverage (so a gap in monitoring is visible) and uptime, then the outages. Apply any other exclusions your terms allow by hand.

## Cost and limits

Checked against Cloudflare's documentation in December 2026; confirm current numbers before relying on them.

- **Workers Free:** 100,000 requests a day, 5 cron triggers per account, 50 subrequests and 10 ms of CPU per invocation. One run a minute is 1,440 invocations a day. The same limit of 50 applies to D1 queries per run. A healthy minute uses about two queries per page. The worst minute is a whole outage starting while `/health` also fails and the nightly prune runs: five queries per page and 14 more, so six pages use 44 and eight would not fit.
- **D1 Free:** 100,000 rows written and 5 million rows read a day. A probe writes about three rows a minute (the result and two running totals), roughly 4,300 a day, so six probes stay near a quarter of the limit.
- Rows are kept 400 days, pruned nightly at 03:30 UTC.

If a run exceeds the free CPU limit, the Workers Paid plan raises it.

## What it does not cover

- Whether a page works for a signed-in person. It checks what an anonymous visitor gets.
- Redirect targets: a redirect counts as up.
- Planned maintenance for your users beyond the notice on the page.
- Anything behind `/health` beyond the checks in `config/allgood.rb`.
- The health of Cloudflare itself. If Cloudflare is down, so are the monitor and the page.
- Paging or escalation: alerts go to one webhook and one email address.

## What has not been tried

This code was developed from a production deployment, but this version has been checked only locally: the Node tests (real SQLite running the migration), the type check and `wrangler deploy --dry-run`. The deploy workflow, the email binding and the helper scripts against a real D1 database have not been run against a real Cloudflare account.
