#!/usr/bin/env node
// Visits one by one, newest first: where each visitor came from, which pages
// they read and for how long, and what they did. Bots are left out.
//
//   node scripts/analytics/visits.mjs --database my-analytics --site example.com [--from 2026-12-01] [--to 2026-12-08]
//                                     [--country DE] [--limit 20] [/pricing/ ...]
//
// Paths keep only the visits that opened one of them. The period and the
// database work as in report.mjs, --local, --config and --persist-to included.
// `--site` is required: with it, D1 reads only that period's rows.
import { parseArgs } from 'node:util'
import { pathToFileURL } from 'node:url'
import { d1Query, period, siteHost } from './report.mjs'

const AUTOMATIC = new Set(['pageview', '404', 'Outbound Link: Click', 'File Download', 'Form: Submission'])
const NEW_VISIT_AFTER = 30 * 60 * 1000

// Anybody can post to /p/e, so a path or event name may hold terminal escape codes.
const clean = value =>
  String(value ?? '')
    .replace(/\p{Cc}/gu, '')
    .slice(0, 120)
const duration = ms => (ms < 60000 ? `${Math.round(ms / 1000)} s` : `${Math.round(ms / 60000)} min`)

export function load({ query, site, from, to }) {
  const rows = view => query(`SELECT * FROM ${view} WHERE site = '${siteHost(site)}' AND at >= '${from}' AND at < '${to}' ORDER BY at, id`)
  return visits(rows('human_hits'), rows('human_engagements'))
}

// A new visit starts after 30 minutes without a hit from the same visitor.
export function visits(hits, engagements) {
  const all = []
  const reports = Map.groupBy(engagements, e => e.visitor)
  for (const [visitor, rows] of Map.groupBy(hits, h => h.visitor)) {
    const own = []
    for (const hit of rows) {
      const last = own.at(-1)?.hits.at(-1)
      if (!last || Date.parse(hit.at) - Date.parse(last.at) > NEW_VISIT_AFTER) own.push({ visitor, hits: [], engagements: [] })
      own.at(-1).hits.push(hit)
    }
    // A tab can stay open for hours, so a report belongs to the last visit that began before it.
    for (const e of reports.get(visitor) ?? []) (own.findLast(v => v.hits[0].at <= e.at) ?? own[0]).engagements.push(e)
    all.push(...own)
  }
  return all.sort((a, b) => b.hits[0].at.localeCompare(a.hits[0].at))
}

export function story({ hits, engagements }) {
  const [first] = hits
  const reports = Map.groupBy(engagements, e => e.path)
  const told = new Set()
  const steps = hits.map(hit => {
    if (hit.name !== 'pageview') return `    ${AUTOMATIC.has(hit.name) ? '·' : '★'} ${clean(hit.name)}${detail(hit)}`
    const reading = told.has(hit.path) ? '' : read(reports.get(hit.path) ?? [])
    told.add(hit.path)
    return `    ${clean(hit.path)}${reading}`
  })
  const place = [first.city, first.region, first.country].filter(Boolean).map(clean).join(', ') || 'somewhere'
  const head = [first.at.slice(0, 16).replace('T', ' '), place, clean(first.network), [first.device, first.os, first.browser].map(clean).join(', ')]
  const source = first.utm_source ?? first.referrer
  return [`${head.filter(Boolean).join('  ')}${source ? `  from ${clean(source)}` : ''}`, ...steps].join('\n')
}

// One page view sends several reports, so time is their sum and scroll the maximum.
function read(reports) {
  if (!reports.length) return ''
  const time = reports.reduce((sum, r) => sum + (r.engaged_ms ?? 0), 0)
  return `  ${duration(time)}, ${Math.max(...reports.map(r => r.scroll_depth ?? 0))}% scrolled`
}

function detail(hit) {
  try {
    const { url, path, placement, form } = JSON.parse(hit.props) ?? {}
    const value = clean(url ?? path ?? placement ?? form)
    return value && ` (${value})`
  } catch {
    return ''
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const { values, positionals: paths } = parseArgs({
      allowPositionals: true,
      options: {
        database: { type: 'string', default: process.env.ANALYTICS_D1_DATABASE },
        site: { type: 'string' },
        from: { type: 'string' },
        to: { type: 'string' },
        country: { type: 'string' },
        limit: { type: 'string', default: '20' },
        local: { type: 'boolean', default: false },
        config: { type: 'string' },
        'persist-to': { type: 'string' }
      }
    })
    if (!values.database) throw new Error('Name the D1 database with --database or ANALYTICS_D1_DATABASE')
    if (!values.site) throw new Error('Name the website with --site, such as --site example.com')
    const limit = Number(values.limit)
    if (!Number.isInteger(limit) || limit < 1) throw new Error('--limit must be a whole number above zero')
    if (paths.some(path => !path.startsWith('/'))) throw new Error('A page starts with a slash, such as /pricing/')

    const { from, to } = period(values)
    const country = values.country?.toUpperCase()
    const query = d1Query({ database: values.database, local: values.local, config: values.config, persistTo: values['persist-to'] })
    const found = load({ query, site: values.site, from, to })
      .filter(visit => !country || visit.hits[0].country === country)
      .filter(visit => !paths.length || visit.hits.some(hit => paths.includes(hit.path)))

    console.log(`${found.length} visits to ${values.site}, ${from} to ${to}${found.length > limit ? `, the newest ${limit}` : ''}\n`)
    for (const visit of found.slice(0, limit)) console.log(`${story(visit)}\n`)
  } catch (error) {
    console.error(error.message)
    process.exit(1)
  }
}
