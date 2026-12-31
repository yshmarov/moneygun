#!/usr/bin/env node
// Website statistics from the analytics D1 database: visitors, visits, top
// pages, referrers, campaigns, events and countries for a period.
//
//   node scripts/analytics/report.mjs --database my-analytics [--from 2026-12-01] [--to 2026-12-08]
//                                     [--site example.com] [--include-bots] [--json]
//                                     [--local [--config wrangler.json] [--persist-to dir]]
//
// The period is [from, to): `to` itself is excluded. It defaults to the last 7
// days. The database name can also come from ANALYTICS_D1_DATABASE. Queries run
// through `wrangler d1 execute`, so wrangler must be installed and logged in
// (or CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID set); --local reads a
// local database instead (with wrangler's --config and --persist-to when it
// was created with them).
import { execFileSync } from 'node:child_process'
import { parseArgs } from 'node:util'
import { pathToFileURL } from 'node:url'

const DAY = 86400000
const TIMESTAMP = /^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}:\d{2}Z)?$/
const HOST = /^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/i

// `from` and `to` end up inside SQL text, so they are only ever accepted in the
// canonical form the collector writes: 2026-12-01T00:00:00Z.
export function timestamp(value, flag) {
  if (!TIMESTAMP.test(value) || Number.isNaN(Date.parse(value))) {
    throw new Error(`--${flag} must be a date (2026-12-01) or a UTC timestamp (2026-12-01T00:00:00Z), got "${value}"`)
  }
  return new Date(value.length === 10 ? `${value}T00:00:00Z` : value).toISOString().replace(/\.\d{3}Z$/, 'Z')
}

export function period({ from, to, now = new Date() } = {}) {
  const end = to ? timestamp(to, 'to') : now.toISOString().replace(/\.\d{3}Z$/, 'Z')
  const start = from ? timestamp(from, 'from') : new Date(Date.parse(end) - 7 * DAY).toISOString().replace(/\.\d{3}Z$/, 'Z')
  if (Date.parse(start) >= Date.parse(end)) throw new Error('--from must be before --to')
  return { from: start, to: end }
}

// Ends up inside SQL text too.
export function siteHost(value) {
  if (!HOST.test(value)) throw new Error(`--site must be a host name, got "${value}"`)
  return value
}

// `query(sql)` runs one statement and returns its rows. The default runs it on
// D1; tests pass a function over SQLite.
export function report({ query, from, to, site, includeBots = false }) {
  const hits = includeBots ? 'hits' : 'human_hits'
  const engagements = includeBots ? 'engagements' : 'human_engagements'
  const where = `${site ? `site = '${siteHost(site)}' AND ` : ''}at >= '${from}' AND at < '${to}'`
  const rows = sql => query(sql)

  const [totals] = rows(`SELECT count(DISTINCT visitor) AS visitors, coalesce(sum(name = 'pageview'), 0) AS pageviews FROM ${hits} WHERE ${where}`)
  // A visit is a run of hits from one visitor with no gap over 30 minutes.
  const [visits] = rows(
    `SELECT count(*) AS visits FROM (
       SELECT at, lag(at) OVER (PARTITION BY site, visitor ORDER BY at) AS previous FROM ${hits} WHERE visitor IS NOT NULL AND ${where}
     ) WHERE previous IS NULL OR strftime('%s', at) - strftime('%s', previous) > 1800`
  )
  const [reading] = rows(
    `SELECT count(*) AS pages, round(avg(ms) / 1000.0, 1) AS seconds, round(avg(scroll)) AS scroll
     FROM (SELECT sum(engaged_ms) AS ms, max(scroll_depth) AS scroll FROM ${engagements} WHERE ${where} GROUP BY site, visitor, path)`
  )

  return {
    from,
    to,
    site: site || 'all sites',
    people: !includeBots,
    totals: {
      visitors: totals.visitors,
      visits: visits.visits,
      pageviews: totals.pageviews,
      'pages read': reading.pages,
      'avg seconds read': reading.seconds ?? 0,
      'avg % scrolled': reading.scroll ?? 0
    },
    pages: rows(
      `SELECT path, count(*) AS pageviews, count(DISTINCT visitor) AS visitors FROM ${hits} WHERE name = 'pageview' AND ${where} GROUP BY path ORDER BY pageviews DESC, path LIMIT 15`
    ),
    referrers: rows(
      `SELECT coalesce(referrer, 'Direct / None') AS referrer, count(DISTINCT visitor) AS visitors FROM ${hits} WHERE name = 'pageview' AND ${where} GROUP BY 1 ORDER BY visitors DESC, 1 LIMIT 15`
    ),
    campaigns: rows(
      `SELECT utm_source, utm_medium, utm_campaign, count(DISTINCT visitor) AS visitors FROM ${hits} WHERE utm_source IS NOT NULL AND ${where} GROUP BY 1, 2, 3 ORDER BY visitors DESC, 1, 2, 3 LIMIT 15`
    ),
    events: rows(
      `SELECT name, count(*) AS events, count(DISTINCT visitor) AS visitors FROM ${hits} WHERE name != 'pageview' AND ${where} GROUP BY name ORDER BY events DESC, name LIMIT 20`
    ),
    countries: rows(
      `SELECT coalesce(country, 'Unknown') AS country, count(DISTINCT visitor) AS visitors FROM ${hits} WHERE ${where} GROUP BY 1 ORDER BY visitors DESC, 1 LIMIT 15`
    )
  }
}

// wrangler prints JSON as [{ results: [...], success, meta }]; older versions
// put a banner before it, and wrangler may add a hint after it.
export function wranglerRows(output) {
  const json = JSON.parse(output.slice(output.search(/^\[/m), output.lastIndexOf(']') + 1))
  return json[0]?.results ?? []
}

export function d1Query({ database, local = false, config, persistTo }) {
  return sql => {
    const args = ['d1', 'execute', database, local ? '--local' : '--remote', '--json', '--command', sql]
    if (config) args.push('--config', config)
    if (persistTo) args.push('--persist-to', persistTo)
    return wranglerRows(execFileSync('wrangler', args, { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 }))
  }
}

function print(result) {
  console.log(`Website statistics, ${result.from} to ${result.to}, ${result.site}${result.people ? '' : ', including bots'}\n`)
  console.table({ totals: result.totals })
  for (const section of ['pages', 'referrers', 'campaigns', 'events', 'countries']) {
    console.log(`\n${section}`)
    if (result[section].length) console.table(result[section])
    else console.log('  (none)')
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const { values } = parseArgs({
      options: {
        database: { type: 'string', default: process.env.ANALYTICS_D1_DATABASE },
        from: { type: 'string' },
        to: { type: 'string' },
        site: { type: 'string' },
        'include-bots': { type: 'boolean', default: false },
        local: { type: 'boolean', default: false },
        config: { type: 'string' },
        'persist-to': { type: 'string' },
        json: { type: 'boolean', default: false }
      }
    })
    if (!values.database) throw new Error('Name the D1 database with --database or ANALYTICS_D1_DATABASE')

    const result = report({
      query: d1Query({ database: values.database, local: values.local, config: values.config, persistTo: values['persist-to'] }),
      ...period(values),
      site: values.site,
      includeBots: values['include-bots']
    })
    if (values.json) console.log(JSON.stringify(result, null, 2))
    else print(result)
  } catch (error) {
    console.error(error.message)
    process.exit(1)
  }
}
