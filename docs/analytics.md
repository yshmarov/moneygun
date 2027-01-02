# Website analytics

The Hugo website can measure its own visits without an outside analytics service. A small script served from the site reports page views and events to a Cloudflare Pages Function, which stores them in a Cloudflare D1 database that you own. It is off by default: a fresh clone loads no script and sends nothing.

This page says what the code does. It is not legal advice; whether and how you must tell visitors about it depends on where you operate and who your visitors are. `website/content/analytics.md` is a short, factual notice to start from.

The Rails application has no part in this. It covers the marketing website only.

## What is collected

Every tracked page view or event becomes one row in `hits`:

| Field                                      | Content                                                                                                                                                                            |
| ------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `at`, `site`                               | UTC time (to the second) and the host name of the site                                                                                                                             |
| `name`                                     | `pageview`, `404`, `Outbound Link: Click`, `File Download`, `Form: Submission`, or the name of an event you send                                                                   |
| `path`                                     | The page's path, without its query string                                                                                                                                          |
| `referrer`                                 | The referring site's host name only (for example `google.com`), not the referring address                                                                                          |
| `utm_source`, `utm_medium`, `utm_campaign` | Campaign tags in the page address, cut to 100 characters                                                                                                                           |
| `props`                                    | Properties of an event, as JSON: up to 20 text, number or true/false values. A value that is a web address is reduced to its origin and path                                       |
| `country`, `region`, `city`                | Cloudflare's guess from the connection                                                                                                                                             |
| `asn`, `network`                           | The network the connection comes from and its operator, for example an ISP or a cloud provider                                                                                     |
| `device`, `os`, `browser`                  | Broad classes worked out from the user agent: desktop, tablet or mobile; Windows, macOS, Linux, iOS, Android or ChromeOS; Chrome, Safari, Firefox, Edge, Opera or Samsung Internet |
| `visitor`                                  | A salted hash, explained below                                                                                                                                                     |
| `bot_agent`                                | 1 when the user agent looks like a crawler or script, or is missing                                                                                                                |

When a visitor hides or leaves a page, the script also sends a reading-time report, stored in `engagements`: the page path, the visitor hash, how many milliseconds the page was visible since the previous report (capped at 30 minutes per report) and the deepest scroll position as a percentage.

### What is not collected

- No cookies. The script sets none, the collector sets none, and the collector ignores the cookies a request carries.
- No IP address and no user-agent string in any table. The IP address and user agent are used in memory to compute the visitor hash and the device, system and browser classes, then dropped.
- No identifier in the browser. The script stores nothing there for a normal visitor. The only thing it ever writes is a visitor's own opt-out choice (`analytics-opt-out`), described below.
- No query string apart from the three campaign tags, no full referrer address, no form field values, no keystrokes and no mouse movement. The script sends only the path and campaign tags of the page it is on, and only the origin of the referrer; the collector discards anything else it is sent.

Two things can still put personal data in the database, and are yours to avoid: a page path that contains it (for example `/users/jane-doe`), and event properties you send yourself. Properties that are not web addresses are stored as given, up to 300 characters. City and region plus network operator are coarse, but they are more than a country; leave them out of reports you share.

Cloudflare serves the site, so it receives every request, including the script's, in the way it receives any request. That is separate from the database described here.

### The visitor hash

`visitor` is the first 8 bytes of `SHA-256(salt | site | IP address | user agent)` in hex. The salt is 16 random bytes created for each UTC day. The first hit after a day ends deletes the previous days' salts, so a stored hash cannot be recomputed from an IP address afterwards, and a visitor cannot be followed from one day to the next. Counting `DISTINCT visitor` gives unique visitors per day; across several days it counts the same person once per day.

Cloudflare D1's point-in-time recovery (Time Travel) can restore a deleted salt for a while after deletion. Treat the hash as pseudonymous within that window.

### Retention

Rows older than two years are deleted. Pages Functions have no scheduler, so the collector does this on the next hit that reaches the database for that site: a site with no traffic keeps its old rows until it has some. To change the period, change `RETENTION_YEARS` in `scripts/analytics/collect.ts` and your notice together.

## What the script reports

`website/assets/js/tracker.js` is a plain asset, like `campaign.js`; there is no npm build. Hugo publishes it at `/p/s.js`, and it posts to `/p/e`. Neither path carries the word "analytics", which content blockers often match.

- Page views, on load.
- Reading time and scroll depth, when the page is hidden or left. The collector treats visitors who never send one as probable bots (see below).
- Outbound link clicks (`Outbound Link: Click`, with the link's address), and downloads of same-site files ending in a common document or archive extension or carrying a `download` attribute (`File Download`).
- Form submissions (`Form: Submission`, with the form's `id` or `name`).
- 404s: the 404 page reports `404` instead of a page view.
- Named events, with `window.track(name, props)`:

  ```html
  <button onclick="window.track && window.track('Pricing viewed', { plan: 'pro' })">Pricing</button>
  ```

  or from markup, where `data-track` is the event name and each `data-track-*` attribute is a property:

  ```html
  <a href="https://app.example.com/session/new" data-track="Signup start" data-track-placement="header">Sign up</a>
  ```

  Put `data-track` on a `<form>` to name its submission. `window.track` exists once the script has loaded (it is deferred), so guard calls made earlier.

The script does nothing, and stores nothing, when the browser sends Do Not Track or Global Privacy Control, when the visitor has opted out, on `localhost`, on `file:` pages, and in automated browsers (`navigator.webdriver`). The collector independently ignores requests that carry `DNT: 1` or `Sec-GPC: 1`. The site is a plain multi-page site; navigation that never reloads the page (a single-page app) is not tracked.

## Opt-out

A visitor can switch counting off in their browser. The `analytics-optout` shortcode renders the control:

```markdown
{{< analytics-optout >}}
```

It shows whether counting is on, a button to switch it, and a different message when the browser already sends a Do Not Track or Global Privacy Control signal. The script wires it up and keeps the choice in `localStorage` under `analytics-opt-out` (value `1`). That is a preference, not an identifier, and it stays in that browser only. The button is hidden until the script runs, because without the script there is nothing to switch off. Its text is in `website/i18n/en.yaml`; add `website/i18n/<language>.yaml` files with the same keys for other languages.

The starter page `website/content/analytics.md` uses it. It is a draft so that a site that never enables analytics does not publish it. After enabling analytics, remove `draft: true`, review the wording against what you actually collect, and link the page from the footer.

## Set it up

You need a Cloudflare account, the website deployed to Cloudflare Pages (see [deployment](deployment.md#website-deployment)) and `wrangler` ([Cloudflare's CLI](https://developers.cloudflare.com/workers/wrangler/)). Nothing in this repository creates these for you.

1. Create the database. `--jurisdiction eu` restricts where D1 runs and stores data; omit it or choose a location hint if you do not need that.

   ```bash
   wrangler d1 create my-site-analytics --jurisdiction eu
   ```

   Note the database's UUID in the output.

2. Bind it to the Pages project. In the Cloudflare dashboard, open the Pages project, then Settings, Bindings, add a D1 database binding named exactly `ANALYTICS`, for Production (and Preview if you test there). The collector does nothing when the binding is missing, so the site keeps working.

3. Let the deploy workflow create the tables. Set the repository variable `ANALYTICS_D1_DATABASE_ID` to the UUID, and give `CLOUDFLARE_API_TOKEN` Account > D1 > Edit as well as Account > Cloudflare Pages > Edit, or the website deploy stops at the migration step. With the variable set, `.github/workflows/deploy-website.yml` applies `scripts/analytics/migrations/` with `wrangler d1 migrations apply ANALYTICS --remote` before each deploy, using a configuration file it writes at run time. Without the variable, that step is skipped. To apply the migrations by hand, write the same configuration (binding `ANALYTICS`, your `database_id`, and `migrations_dir` pointing at `scripts/analytics/migrations`) to a temporary file and pass it with `--config`.

4. Switch it on in `website/hugo.yaml`:

   ```yaml
   params:
     analytics:
       enabled: true
   ```

   The script is added only to production builds. Under `hugo server` it is left out.

5. Deploy, then check: `https://example.com/p/s.js` returns the script, a `GET` of `https://example.com/p/e` returns 405, and a visit shows up with `wrangler d1 execute my-site-analytics --remote --command "SELECT count(*) FROM hits"` (see querying below). When the built site includes the script, the deploy workflow's smoke test checks the first two.

To try the collector locally against a throwaway database, build with analytics enabled, then from `website/` apply the migrations to a local database and serve the site with the Function (use the same `--persist-to` directory for both; `<config>` is the temporary configuration described above):

```bash
wrangler d1 migrations apply ANALYTICS --local --persist-to /tmp/analytics-state --config <config>
wrangler pages dev public --d1 ANALYTICS=<database_id from the config> --persist-to /tmp/analytics-state
```

Then send a `POST` to `/p/e` with a body such as `{"n":"pageview","u":"http://localhost:8788/"}` and read the row back with `wrangler d1 execute ... --local --persist-to /tmp/analytics-state`. The tracker script itself stays silent on `localhost`.

Each tracked hit is one Function invocation and a few D1 statements, so traffic counts against your Cloudflare plan's limits for both.

### What has not been tried against Cloudflare

The migrations and the collector were run against a local D1 database and `wrangler pages dev`, and the report script was run on that local D1 through `wrangler d1 execute --local`. Creating the database, the dashboard binding, remote migrations, `wrangler d1 execute --remote` (including finding the database by name without a configuration file) and the workflow steps were not run against a real account; check each on your first deploy. The website build was checked with Hugo 0.160; CI pins 0.168.

## Query it

The report script gives the usual numbers for a period (`--to` is exclusive; both default to the last seven days) from D1 alone:

```bash
node scripts/analytics/report.mjs --database my-site-analytics --from 2026-12-01 --to 2026-12-08
node scripts/analytics/report.mjs --database my-site-analytics --site example.com --json
node scripts/analytics/report.mjs --database my-site-analytics --include-bots
```

It prints visitors, visits, page views and average reading time, then top pages, referrers, campaigns, events and countries. It runs `wrangler d1 execute --remote`, so wrangler must be logged in (or `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` set). `--local` reads a local database instead (add `--config` and `--persist-to` if you created it with them, as in the local trial above), `--include-bots` uses the raw tables, and `ANALYTICS_D1_DATABASE` can replace `--database`.

To see visits one by one, with the source, the pages read and for how long, and events:

```bash
node scripts/analytics/visits.mjs --database my-site-analytics --site example.com
node scripts/analytics/visits.mjs --database my-site-analytics --site example.com --country DE /pricing/
```

**Name the site in every query of your own** (`WHERE site = '...' AND at >= '...'`). The indexes start with it, so D1 reads that period's rows and not the whole table. D1's daily limit on rows read covers all databases in the account, and past it the [uptime monitor](uptime.md) cannot record its checks either.

For anything else, use SQL directly:

```bash
wrangler d1 execute my-site-analytics --remote --command \
  "SELECT path, count(*) AS views FROM human_hits WHERE name = 'pageview' AND at >= '2026-12-01' GROUP BY path ORDER BY views DESC LIMIT 10"
```

Things to know when reading the numbers:

- **Visitors** are `count(DISTINCT visitor)`. The hash changes every UTC day, so across days the same person is counted once per day.
- **Visits** follow the usual rule: a new visit starts after 30 minutes without a hit from the same visitor. The report script computes it with a window function over `at`.
- **Time on page and scroll:** one page view sends several reports. Per visitor and path, time is `sum(engaged_ms)` and scroll is `max(scroll_depth)`. A report arrives when the visitor leaves, so the final minutes of a visit are not in yet.
- **Sources** are raw host names (`google.com`), not marketing channel names. `utm_*` tags are separate columns.
- **Events:** filter `hits.name`. Properties are JSON in `props`: `json_extract(props, '$.plan')`.
- `at` is UTC text in the form `2026-12-01T10:00:00Z`, so comparing it with a date string works.

## Filtering bots

Raw `hits` and `engagements` keep everything, so the filtering can be changed later. Two views hold the people:

- `human_hits` leaves out rows with a bot user agent, rows from networks listed in `datacenter_networks`, and visitors who sent neither a reading-time report nor an event (anything but `pageview` and `404`). Bots on home connections load a page and stop; a browser reports reading time when its visitor leaves.
- `human_engagements` is the reading-time reports of those visitors.

The cost of the last rule is that people whose browser never reports (a tab killed on a phone, for example) are not counted either, so expect the human numbers to run lower than tools that count every page view. There is no minimum reading time: it drops real visitors who stay a few seconds.

`datacenter_networks` ships with well-known cloud, hosting and proxy networks. Cloudflare's own network, corporate security gateways and home ISPs are deliberately not listed, because people browse from them. When a crawler slips through, find it by grouping the visitors in `human_hits` by `asn`, `country`, `browser`, `os` and scroll depth: a group that shares one exact scroll depth across countries is usually one bot. Add its network only if people do not browse from it:

```bash
wrangler d1 execute my-site-analytics --remote --command \
  "INSERT INTO datacenter_networks (asn, name) VALUES (64500, 'Example Hosting')"
```

## Change what is collected

Every new field changes what you tell visitors, so do these together:

1. Never store an IP address, a user-agent string, a query string other than campaign tags, or a full referrer address. Rows get read by people and by AI assistants.
2. Add `scripts/analytics/migrations/000N_*.sql` and apply it before the code that needs it deploys (the workflow does this). Otherwise inserts fail, and the collector only logs the failure.
3. Test it in `website/test/analytics-collect.test.mjs`, which runs every migration on real SQLite.
4. Update `website/content/analytics.md` and this page.

## Tests and checks

```bash
node --test 'website/test/*.test.mjs'   # collector, tracker and report script; Node 26, no install
website/bin/check                        # builds the site, with and without analytics enabled
```

The tests run the real migration on SQLite (`node:sqlite`), the real tracker in a fake browser, and the tracker's output through the collector into the human views. The CI workflow for the website runs both.

The collector is TypeScript that Node 26 runs directly and Cloudflare compiles; there is no type-check step in the repository. It was checked once with `tsc` and `@cloudflare/workers-types`, outside the repository.

## Forwarding to an outside service

Nothing is forwarded. If you want to send hits to a hosted analytics service as well, add that in `collect()` in `scripts/analytics/collect.ts`, and update your notice: it changes what leaves your site.
