#!/usr/bin/env node
// Monthly uptime of each monitored page, for status reports or an SLA you offer.
//   node scripts/uptime/report.mjs [2026-12]
//   node scripts/uptime/report.mjs --help
// Defaults to the current month. Maintenance announced early enough is already
// left out; apply any other exclusions your terms allow by hand from the outage
// list. Needs CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID in the environment,
// or `npx wrangler login`.
import { pathToFileURL } from 'node:url'
import { HEALTH } from './src/config.ts'
import { query, readConfig } from './query.mjs'

export function monthRange(month, now = Date.now()) {
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month ?? '')) throw new Error(`Not a month like 2026-12: ${month}`)
  const start = Date.parse(`${month}-01T00:00:00Z`)
  const next = new Date(start)
  next.setUTCMonth(next.getUTCMonth() + 1)
  const end = Math.min(next.getTime(), now)
  return {
    from: new Date(start).toISOString().slice(0, 16),
    to: new Date(next).toISOString().slice(0, 16),
    minutes: Math.max(0, Math.floor((end - start) / 60_000))
  }
}

// `pages` is how many pages are monitored: the "all" row counts a minute as up
// only when every one of them answered.
export async function summarize(query, month, now = Date.now(), pages = 1) {
  const { from, to, minutes } = monthRange(month, now)
  const between = `minute >= '${from}' AND minute < '${to}'`
  const surfaces = await query(
    `SELECT surface, count(*) AS checks, sum(excluded) AS maintenance, coalesce(sum(CASE WHEN excluded = 0 THEN ok END), 0) AS up FROM availability WHERE ${between} GROUP BY surface ORDER BY surface`
  )
  const all =
    pages > 1
      ? await query(
          `SELECT count(*) AS checks, coalesce(sum(excluded), 0) AS maintenance, coalesce(sum(CASE WHEN excluded = 0 THEN all_ok END), 0) AS up FROM (SELECT min(ok) AS all_ok, max(excluded) AS excluded FROM availability WHERE ${between} GROUP BY minute HAVING count(*) = ${Number(pages)})`
        )
      : []
  const incidents = await query(
    `SELECT target, started_at, ended_at FROM incidents WHERE target <> '${HEALTH}' AND started_at < '${to}' AND (ended_at IS NULL OR ended_at >= '${from}') ORDER BY started_at`
  )
  const row = (name, { checks, maintenance, up }) => {
    const measured = checks - maintenance
    return { name, measured, maintenance, coverage: percent(checks, minutes), uptime: percent(up, measured) }
  }
  return { month, minutes, rows: [...surfaces.map(s => row(s.surface, s)), ...all.map(a => row('all together', a))], incidents }
}

const percent = (part, whole) => (whole ? `${((100 * part) / whole).toFixed(3)}%` : 'n/a')

const USAGE = `Monthly uptime per monitored page: minutes measured, minutes left out for announced
maintenance, coverage (measured minutes against the minutes in the month, so a
gap in monitoring shows) and uptime, followed by the outages.

  node scripts/uptime/report.mjs            the current month
  node scripts/uptime/report.mjs 2026-12    a given month
  node scripts/uptime/report.mjs --help

Needs CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID in the environment, or
\`npx wrangler login\`.`

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const arg = process.argv[2]
  if (arg === '--help' || arg === '-h' || arg === 'help') console.log(USAGE)
  else {
    try {
      const month = arg || new Date().toISOString().slice(0, 7)
      const report = await summarize(query, month, Date.now(), readConfig().settings.surfaces.length)

      console.log(`Uptime for ${report.month} (${report.minutes} minutes so far in the month)\n`)
      console.table(report.rows)
      console.log(report.incidents.length ? 'Outages:' : 'No outages recorded.')
      for (const { target, started_at, ended_at } of report.incidents) console.log(`  ${target}: ${started_at} to ${ended_at ?? 'ongoing'} UTC`)
    } catch (error) {
      console.error(error.message)
      process.exitCode = 1
    }
  }
}
