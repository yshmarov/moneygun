// The public status page: current state, 90 days of daily uptime and a day of
// response times for each configured page, plus planned maintenance. The
// application's own /health checks stay internal: their names describe the setup.

import { HEALTH, type Settings } from './config.ts'
import type { Database } from './monitor.ts'

const DAYS = 90
// Phones show the last 30 days: 90 bars there are a pixel wide and a red day vanishes.
const NARROW_DAYS = 30
const STALE_MINUTES = 10
const SLOT_MS = 10 * 60_000
const SLOTS = 144
const DAY_MINUTES = 1440

// A day stays amber while it is down for no more than the target allows over a
// full day, and turns red beyond that. Counted in minutes, not as the day's own
// percentage: one failed check just after midnight would otherwise turn today red.
export function allowedDownMinutes(targetPercent: number) {
  return Math.floor((DAY_MINUTES * (100 - targetPercent)) / 100 + 1e-9)
}

interface Day {
  day: string
  measured: number
  up: number
}

interface Outage {
  id: number
  surface: string
  startedAt: string
  endedAt: string | null
}

interface Maintenance {
  id: number
  announcedAt: string
  startsAt: string
  endsAt: string
  summary: string
}

interface Slot {
  slot: string
  checks: number
  totalMs: number
}

export interface Status {
  appName: string
  appUrl: string
  noticeHours: number
  targetPercent: number
  now: string
  lastCheck: string | null
  surfaces: { key: string; label: string; about: string | null; down: Outage | null; days: Day[]; measured: number; up: number; slots: Slot[] }[]
  outages: Outage[]
  maintenance: Maintenance[]
}

export async function loadStatus(db: Database, now: number, settings: Settings): Promise<Status> {
  const days = Array.from({ length: DAYS }, (_, i) => isoDay(now - (DAYS - 1 - i) * 86_400_000))
  const since = new Date(now - STALE_MINUTES * 60_000).toISOString().slice(0, 16)

  const lastSlot = Math.floor(now / SLOT_MS) * SLOT_MS
  const slots = Array.from({ length: SLOTS }, (_, i) => new Date(lastSlot - (SLOTS - 1 - i) * SLOT_MS).toISOString().slice(0, 16))

  const [daily, latest, incidents, responses, maintenance] = await Promise.all([
    db.prepare('SELECT day, surface, measured, up FROM daily WHERE day >= ?').bind(days[0]).all<Day & { surface: string }>(),
    db.prepare('SELECT max(minute) AS minute FROM availability WHERE minute >= ?').bind(since).first<{ minute: string | null }>(),
    db
      .prepare(
        `SELECT id, target, started_at, ended_at FROM incidents WHERE target <> '${HEALTH}' AND (ended_at IS NULL OR ended_at >= ?) ORDER BY started_at DESC`
      )
      .bind(days[0])
      .all<{ id: number; target: string; started_at: string; ended_at: string | null }>(),
    db
      .prepare('SELECT slot, surface, checks, total_ms FROM response_times WHERE slot >= ?')
      .bind(slots[0])
      .all<{ slot: string; surface: string; checks: number; total_ms: number }>(),
    db
      .prepare('SELECT id, announced_at, starts_at, ends_at, summary FROM maintenance WHERE ends_at >= ? ORDER BY starts_at')
      .bind(days[0])
      .all<{ id: number; announced_at: string; starts_at: string; ends_at: string; summary: string }>()
  ])

  const known = new Set(settings.surfaces.map(surface => surface.key))
  const outages = incidents.results
    .filter(row => known.has(row.target))
    .map(row => ({ id: row.id, surface: row.target, startedAt: row.started_at, endedAt: row.ended_at }))

  return {
    appName: settings.appName,
    appUrl: settings.baseUrl,
    noticeHours: settings.noticeHours,
    targetPercent: settings.targetPercent,
    now: new Date(now).toISOString().slice(0, 16),
    lastCheck: latest?.minute ?? null,
    outages,
    maintenance: maintenance.results.map(row => ({
      id: row.id,
      announcedAt: row.announced_at,
      startsAt: row.starts_at,
      endsAt: row.ends_at,
      summary: row.summary
    })),
    surfaces: settings.surfaces.map(({ key, name: label, about }) => {
      const rows = daily.results.filter(row => row.surface === key)
      const series = days.map(day => rows.find(row => row.day === day) ?? { day, measured: 0, up: 0 })
      return {
        key,
        label,
        about,
        down: outages.find(outage => outage.surface === key && !outage.endedAt) ?? null,
        days: series,
        measured: series.reduce((sum, day) => sum + day.measured, 0),
        up: series.reduce((sum, day) => sum + day.up, 0),
        slots: slots.map(slot => {
          const row = responses.results.find(row => row.surface === key && row.slot === slot)
          return { slot, checks: row?.checks ?? 0, totalMs: row?.total_ms ?? 0 }
        })
      }
    })
  }
}

export function renderStatus(status: Status): string {
  const down = status.surfaces.filter(surface => surface.down)
  const brief = allowedDownMinutes(status.targetPercent)
  const inProgress = status.maintenance.some(item => isInProgress(item, status.now))
  const headline = !status.lastCheck
    ? { tone: 'stale', text: 'Monitoring data is delayed' }
    : down.length
      ? {
          tone: 'down',
          text: unavailableText(
            down.map(surface => surface.label),
            status.surfaces.length
          )
        }
      : inProgress
        ? { tone: 'maintenance', text: 'Planned maintenance is in progress' }
        : { tone: 'up', text: 'All services are operational' }
  const current = status.maintenance.filter(item => item.endsAt > status.now)
  const past = status.maintenance.filter(item => item.endsAt <= status.now).reverse()
  const scale = chartScale(status)

  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escape(status.appName)} status</title>
<meta name="description" content="${escape(`Current availability and ${DAYS}-day uptime of ${status.appName}.`)}">
<link rel="alternate" type="application/atom+xml" title="${escape(status.appName)} status" href="${FEED_PATH}">
<style>${STYLE}</style>
</head>
<body>
<header class="top">
<div>
<a class="brand" href="${escape(status.appUrl)}/">${escape(status.appName)}</a>
<a class="feed" href="${FEED_PATH}">Atom feed</a>
</div>
</header>
<main>
<div class="headline ${headline.tone}">
${ICONS[headline.tone]}
<div>
<h1>${escape(headline.text)}</h1>
<p class="muted">${status.lastCheck ? `Last check: ${escape(formatMinute(status.lastCheck))} UTC` : `No check in the past ${STALE_MINUTES} minutes`}</p>
</div>
</div>
${
  current.length
    ? `<section class="notice" aria-labelledby="maintenance">
<h2 id="maintenance">Planned maintenance</h2>
<ul>${current.map(item => `<li>${renderMaintenance(item, status.now)}</li>`).join('')}</ul>
</section>`
    : ''
}
${status.surfaces.map(surface => renderSurface(surface, !status.lastCheck, inProgress, scale, brief)).join('\n')}
<ul class="legend" aria-label="Daily bar colours">
<li><span class="up"></span>No downtime</li>
${brief ? `<li><span class="brief"></span>Up to ${brief} min down</li>` : ''}
<li><span class="down"></span>${brief ? `More than ${brief} min down` : 'Down'}</li>
<li><span class="none"></span>No data</li>
</ul>
<section class="history" aria-labelledby="outages">
<h2 id="outages">Outages in the past ${DAYS} days</h2>
${
  status.outages.length
    ? `<ul>${status.outages.map(outage => `<li>${renderOutage(outage, status)}</li>`).join('')}</ul>`
    : '<p class="muted">No outages longer than one minute.</p>'
}
</section>
${
  past.length
    ? `<section class="history" aria-labelledby="past-maintenance">
<h2 id="past-maintenance">Maintenance in the past ${DAYS} days</h2>
<ul>${past.map(item => `<li><strong>${escape(item.summary)}</strong> <span class="muted">${escape(formatRange(item.startsAt, item.endsAt))}</span></li>`).join('')}</ul>
</section>`
    : ''
}
<footer>
<p>Each service is checked every minute from Cloudflare's network, outside the application's own hosting, on one representative page. A minute counts as down when the page does not answer with a non-error status or lacks the content it should show. Two or more down minutes in a row are listed as an outage. A day stays amber while its downtime is within the ${escape(String(status.targetPercent))}% target and turns red beyond it. Planned maintenance announced here at least ${status.noticeHours} hours ahead is left out of the uptime figure. Times are in UTC.</p>
</footer>
</main>
</body>
</html>`
}

export const FEED_PATH = '/feed.atom'

// Atom, not RSS: an outage entry changes when it ends, and Atom's updated lets
// a reader show it again. Ids come from the rows, so an entry keeps its id.
export function renderFeed(status: Status, origin: string): string {
  const host = new URL(origin).host
  const name = escape(status.appName)
  const entries = [
    ...status.outages.map(outage => {
      const label = status.surfaces.find(surface => surface.key === outage.surface)?.label ?? outage.surface
      return {
        id: `tag:${host},2026:outage/${outage.id}`,
        title: outage.endedAt ? `${label}: outage resolved` : `${label}: unavailable`,
        published: outage.startedAt,
        updated: outage.endedAt ?? outage.startedAt,
        summary: outage.endedAt
          ? `Unavailable ${formatRange(outage.startedAt, outage.endedAt, ' UTC')}.`
          : `Unavailable since ${formatMinute(outage.startedAt)} UTC.`
      }
    }),
    ...status.maintenance.map(item => ({
      id: `tag:${host},2026:maintenance/${item.id}`,
      title: `Planned maintenance: ${item.summary}`,
      published: item.announcedAt,
      updated: item.announcedAt,
      summary: `${formatRange(item.startsAt, item.endsAt, ' UTC')}. The services may be unavailable for part of this time.`
    }))
  ].sort((a, b) => b.updated.localeCompare(a.updated))

  return `<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
<id>tag:${host},2026:status</id>
<title>${name} status</title>
<subtitle>Outages and planned maintenance of ${name}.</subtitle>
<link rel="self" type="application/atom+xml" href="${origin}${FEED_PATH}"/>
<link rel="alternate" type="text/html" href="${origin}/"/>
<author><name>${name}</name></author>
<updated>${atomTime(entries[0]?.updated ?? status.now)}</updated>
${entries
  .map(
    entry => `<entry>
<id>${entry.id}</id>
<title>${escape(entry.title)}</title>
<link rel="alternate" type="text/html" href="${origin}/"/>
<published>${atomTime(entry.published)}</published>
<updated>${atomTime(entry.updated)}</updated>
<summary>${escape(entry.summary)}</summary>
</entry>`
  )
  .join('\n')}
</feed>
`
}

function atomTime(minute: string) {
  return `${minute}:00Z`
}

function renderSurface(surface: Status['surfaces'][number], stale: boolean, maintenance: boolean, scale: number, brief: number) {
  const state = surface.down
    ? { tone: 'down', text: `Unavailable since ${formatMinute(surface.down.startedAt)}` }
    : stale
      ? { tone: 'stale', text: 'No recent data' }
      : maintenance
        ? { tone: 'maintenance', text: 'Under maintenance' }
        : { tone: 'up', text: 'Operational' }
  const firstMeasured = surface.days.find(day => day.measured > 0)
  const withDowntime = surface.days.filter(day => day.measured > day.up).length
  const measuredDays = surface.days.filter(day => day.measured > 0).length
  const summary = firstMeasured
    ? `${formatPercent(surface.up, surface.measured)} uptime ${measuredDays < DAYS ? `since ${formatDay(firstMeasured.day)}` : `over ${DAYS} days`}`
    : 'No measurements yet'
  const barsLabel = `${measuredDays} measured days: ${withDowntime} with downtime, ${measuredDays - withDowntime} without.`

  const id = `surface-${surface.key}`
  return `<section class="surface" aria-labelledby="${id}">
<div class="surface-head">
<h2 id="${id}">${escape(surface.label)}</h2>
<span class="state ${state.tone}">${escape(state.text)}</span>
</div>
${surface.about ? `<p class="about">${escape(surface.about)}</p>` : ''}
<p class="sr-only">${barsLabel}</p>
<div class="bars" aria-hidden="true">${surface.days.map(day => renderDay(day, brief)).join('')}</div>
<div class="scale"><span aria-hidden="true"><span class="wide">${DAYS}</span><span class="narrow">${NARROW_DAYS}</span> days ago</span><span>${escape(summary)}</span><span aria-hidden="true">Today</span></div>
${renderResponseTimes(surface, scale)}
</section>`
}

// Drawn here, not by a script: the page's policy allows none, and it has to load
// when little else does. Each slot's target is the full height of the chart, and
// tabindex lets a click or a tap hold its reading, which a title never showed.
function renderResponseTimes({ label, slots }: Status['surfaces'][number], scale: number) {
  const checks = slots.reduce((sum, slot) => sum + slot.checks, 0)
  if (!checks) return ''

  const average = Math.round(slots.reduce((sum, slot) => sum + slot.totalMs, 0) / checks)
  const x = (index: number) => index + 0.5
  const y = (slot: Slot) => (100 - (100 * slot.totalMs) / slot.checks / scale).toFixed(1)
  const runs: number[][] = []
  slots.forEach((slot, index) => {
    if (!slot.checks) return
    if (index > 0 && slots[index - 1].checks) runs[runs.length - 1].push(index)
    else runs.push([index])
  })
  const points = (run: number[]) => run.map(index => `${x(index)},${y(slots[index])}`).join('L')

  return `<div class="response">
<h3>Response time, past 24 hours</h3><span class="average">${average} ms on average</span>
<div class="chart">
<svg viewBox="0 0 ${SLOTS} 100" preserveAspectRatio="none" role="img" aria-label="${escape(`${label}: ${average} ms on average over the past 24 hours.`)}">
<path class="grid" d="M0,0H${SLOTS}M0,50H${SLOTS}M0,100H${SLOTS}"/>
${runs.map(run => `<path class="area" d="M${x(run[0])},100L${points(run)}L${x(run[run.length - 1])},100Z"/><path class="line" d="M${points(run)}${run.length === 1 ? 'h0' : ''}"/>`).join('')}
</svg>
<div class="hits" aria-hidden="true">${slots.map((slot, index) => (slot.checks ? `<span tabindex="-1"><i style="--x:${(x(index) / SLOTS).toFixed(4)};--y:${y(slot)}%"></i><span class="readout">${slot.slot.slice(11)} UTC: <strong>${Math.round(slot.totalMs / slot.checks)} ms</strong></span></span>` : '<span></span>')).join('')}</div>
<span class="tick top-tick" aria-hidden="true">${formatMs(scale)}</span><span class="tick mid-tick" aria-hidden="true">${formatMs(scale / 2)}</span>
</div>
<div class="scale" aria-hidden="true"><span>24 hours ago</span><span>Now</span></div>
</div>`
}

// One scale for both charts, so their heights compare.
function chartScale(status: Status) {
  const highest = Math.max(...status.surfaces.flatMap(surface => surface.slots.map(slot => (slot.checks ? slot.totalMs / slot.checks : 0))))
  return [200, 500, 1000, 2000, 5000, 10_000].find(step => step >= highest) ?? 20_000
}

function unavailableText(labels: string[], total: number) {
  if (labels.length === total && total > 1) return 'All services are unavailable'
  return labels.length === 1 ? `${labels[0]} is unavailable` : `${labels.length} of ${total} services are unavailable`
}

function formatMs(ms: number) {
  return ms >= 1000 ? `${ms / 1000} s` : `${ms} ms`
}

function isInProgress(item: Maintenance, now: string) {
  return item.startsAt <= now && item.endsAt > now
}

function renderMaintenance(item: Maintenance, now: string) {
  return `<strong>${escape(item.summary)}</strong> <span class="badge">${isInProgress(item, now) ? 'In progress' : 'Scheduled'}</span>
<p>${escape(formatRange(item.startsAt, item.endsAt, ' UTC'))}. The services may be unavailable for part of this time.</p>
<p class="muted">Announced ${escape(formatMinute(item.announcedAt))} UTC</p>`
}

function renderDay(day: Day, brief: number) {
  const downMinutes = day.measured - day.up
  const tone = day.measured === 0 ? 'none' : downMinutes === 0 ? 'up' : downMinutes <= brief ? 'brief' : 'down'
  const detail =
    tone === 'none' ? 'No data' : tone === 'up' ? 'No downtime' : `${downMinutes} min down, ${formatPercent(day.up, day.measured)} uptime`
  return `<span class="${tone}" tabindex="-1"><span class="tip"><strong>${escape(formatDay(day.day))}</strong>${escape(detail)}</span></span>`
}

function renderOutage(outage: Outage, status: Status) {
  const label = escape(status.surfaces.find(surface => surface.key === outage.surface)?.label ?? outage.surface)
  const end = outage.endedAt ?? status.now
  const range = outage.endedAt
    ? formatRange(outage.startedAt, outage.endedAt)
    : `since ${formatMinute(outage.startedAt)}, ongoing (${minutesBetween(outage.startedAt, end)} min)`
  return `<strong>${label}</strong> <span class="muted">${escape(range)}</span>`
}

function isoDay(time: number) {
  return new Date(time).toISOString().slice(0, 10)
}

function formatDay(day: string) {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })
}

function formatMinute(minute: string) {
  return `${formatDay(minute.slice(0, 10))}, ${minute.slice(11)}`
}

function formatRange(start: string, end: string, zone = '') {
  const until = end.slice(0, 10) === start.slice(0, 10) ? end.slice(11) : formatMinute(end)
  return `${formatMinute(start)} to ${until}${zone} (${minutesBetween(start, end)} min)`
}

function minutesBetween(start: string, end: string) {
  return Math.max(1, Math.round((Date.parse(`${end}Z`) - Date.parse(`${start}Z`)) / 60_000))
}

// Rounded down, so a month with any downtime never reads as 100%.
function formatPercent(up: number, measured: number) {
  if (up === measured) return '100%'
  return `${(Math.floor((10_000 * up) / measured) / 100).toFixed(2)}%`
}

function escape(text: string) {
  return text.replace(/[&<>"']/g, char => `&#${char.charCodeAt(0)};`)
}

// Heroicons, 24px outline.
const icon = (path: string) => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${path}"/></svg>`
const ICONS: Record<string, string> = {
  up: icon('M9 12.75 11.25 15 15 9.75M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z'),
  down: icon('M12 9v3.75m9-.75a9 9 0 1 1-18 0 9 9 0 0 1 18 0Zm-9 3.75h.008v.008H12v-.008Z'),
  stale: icon('M12 6v6h4.5m4.5 0a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z'),
  maintenance: icon(
    'M11.42 15.17 17.25 21A2.652 2.652 0 0 0 21 17.25l-5.877-5.877M11.42 15.17l2.496-3.03c.317-.384.74-.626 1.208-.766M11.42 15.17l-4.655 5.653a2.548 2.548 0 1 1-3.586-3.586l6.837-5.63m5.108-.233c.55-.164 1.163-.188 1.743-.14a4.5 4.5 0 0 0 4.486-6.336l-3.276 3.277a3.004 3.004 0 0 1-2.25-2.25l3.276-3.276a4.5 4.5 0 0 0-6.336 4.486c.091 1.076-.071 2.264-.904 2.95l-.102.085m-1.745 1.437L5.909 7.5H4.5L2.25 3.75l1.5-1.5L7.5 4.5v1.409l4.26 4.26m-1.745 1.437 1.745-1.437m6.615 8.206L15.75 15.75M4.867 19.125h.008v.008h-.008v-.008Z'
  )
}

const STYLE = `
:root{color-scheme:light dark;--bg:#fff;--fg:#111;--muted:#5b6170;--card:#f4f5f7;--line:#e3e5ea;--up:#1a7f4b;--brief:#e0a100;--down:#c4302b;--none:#d3d6dc;--link:oklch(47% 0.15 256)}
@media (prefers-color-scheme:dark){:root{--bg:#000;--fg:#f2f3f5;--muted:#a3a9b6;--card:#16181c;--line:#2a2d33;--up:#3fb47a;--brief:#f0b93a;--down:#ef5b55;--none:#3a3e46;--link:oklch(72% 0.13 256)}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:1rem/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;overflow-wrap:break-word}
main,.top>div{max-width:50rem;margin:0 auto;padding:0 1.25rem}
main{padding-bottom:3rem}
a{color:var(--link)}
.top{border-bottom:1px solid var(--line)}
.top>div{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:.25rem 1.5rem;padding-block:.75rem}
.brand{display:flex;align-items:center;min-height:2rem;font-weight:600;color:var(--fg);text-decoration:none}
.feed{font-size:.875rem}
h1{font-size:1.625rem;line-height:1.25;margin:0;text-wrap:balance}
h2{font-size:1rem;margin:0}
h3{font-size:.8125rem;font-weight:600;margin:0}
.headline{display:flex;align-items:center;gap:1rem;margin:2.5rem 0 2rem}
.headline>div{min-width:0}
.headline svg{flex:none;margin-left:-.375rem;width:3.5rem;height:3.5rem;fill:none;stroke:currentColor;stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}
.headline p{margin:.125rem 0 0;font-size:.875rem}
.up>svg,.state.up{color:var(--up)}.down>svg,.state.down{color:var(--down)}.stale>svg,.state.stale{color:var(--muted)}.maintenance>svg,.state.maintenance{color:var(--link)}
.notice{border:1px solid var(--link);border-radius:.75rem;padding:1.25rem;margin-bottom:1rem}
.notice ul,.history ul{list-style:none;margin:0;padding:0}
.notice li{margin-top:.75rem}.notice li+li{padding-top:.75rem;border-top:1px solid var(--line)}
.notice p{margin:.125rem 0 0;font-size:.875rem}
.badge{display:inline-block;margin-left:.375rem;padding:0 .5rem;border:1px solid currentColor;border-radius:1rem;font-size:.75rem;font-weight:600;color:var(--link)}
.surface{background:var(--card);border-radius:.75rem;padding:1.25rem;margin-bottom:1rem}
.surface-head{display:flex;justify-content:space-between;align-items:baseline;gap:0 1rem;flex-wrap:wrap}
.about{margin:.25rem 0 .875rem;font-size:.875rem;color:var(--muted)}
.state{font-size:.875rem;font-weight:600}
.sr-only{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
.bars{display:flex;gap:2px;height:2.25rem}
.bars>span{position:relative;flex:1;border-radius:2px;background:var(--none);outline:none;transition:opacity .1s}
.bars:is(:hover,:has(:focus))>span:not(:hover,:focus){opacity:.45}
.bars>.up,.legend .up{background:var(--up)}.bars>.brief,.legend .brief{background:var(--brief)}.bars>.down,.legend .down{background:var(--down)}
.tip{position:absolute;z-index:1;bottom:calc(100% + .375rem);left:50%;transform:translateX(-50%);width:max-content;padding:.375rem .625rem;border-radius:.5rem;background:var(--fg);color:var(--bg);font-size:.75rem;line-height:1.35;white-space:nowrap;pointer-events:none;visibility:hidden}
.tip strong{display:block}
.bars>span:is(:hover,:focus)>.tip{visibility:visible}
.bars>span:nth-child(-n+12)>.tip{left:0;transform:none}.bars>span:nth-last-child(-n+12)>.tip{left:auto;right:0;transform:none}
.legend{display:flex;flex-wrap:wrap;gap:.25rem 1.25rem;list-style:none;margin:0;padding:0;font-size:.75rem;color:var(--muted)}
.legend li{display:flex;align-items:center;gap:.375rem}
.legend span{width:.625rem;height:.625rem;border-radius:2px;background:var(--none)}
.scale{display:flex;justify-content:space-between;gap:.5rem;font-size:.75rem;color:var(--muted);margin-top:.5rem}
.scale>span{white-space:nowrap}.scale>span:nth-child(2):not(:last-child){font-weight:600;color:var(--fg);white-space:normal;text-align:center}
.narrow{display:none}
.response{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:baseline;gap:0 1rem;margin-top:1.25rem;padding-top:1rem;border-top:1px solid var(--line);font-size:.8125rem}
.average{color:var(--muted)}
.response:has(.hits>:is(:hover,:focus))>.average{visibility:hidden}
.chart{position:relative;display:grid;grid-template:minmax(0,1fr)/minmax(0,1fr);width:100%;height:5rem;margin-top:1rem;padding-left:3rem}
.chart svg,.hits{grid-area:1/1}
.chart svg{display:block;width:100%;height:100%;overflow:visible}
.chart path{fill:none;vector-effect:non-scaling-stroke}
.chart .grid{stroke:var(--line)}
.chart .line{stroke:var(--link);stroke-width:2;stroke-linejoin:round;stroke-linecap:round}
.chart .area{fill:var(--link);opacity:.1}
.hits{display:grid;grid-template-columns:repeat(${SLOTS},1fr)}
.hits>span{outline:none}
.hits i,.readout{position:absolute;visibility:hidden;pointer-events:none}
.hits>:is(:hover,:focus)>*{visibility:visible}
.hits i{top:0;bottom:0;left:calc(3rem + (100% - 3rem) * var(--x));width:1px;background:var(--muted)}
.hits i::after{content:"";position:absolute;top:var(--y);left:50%;width:.5rem;height:.5rem;border-radius:50%;background:var(--link);box-shadow:0 0 0 2px var(--card);transform:translate(-50%,-50%)}
.readout{right:0;bottom:calc(100% + 1rem);white-space:nowrap}
.tick{position:absolute;left:0;font-size:.75rem;line-height:1;color:var(--muted);transform:translateY(-50%)}.top-tick{top:0}.mid-tick{top:50%}
.response .scale{width:100%;padding-left:3rem}
.history{margin-top:2rem}.history>p{margin:.5rem 0 0}.history ul{margin-top:.75rem}
.history li{padding:.625rem 0;border-top:1px solid var(--line)}
.muted{color:var(--muted)}
footer{margin-top:2.5rem;font-size:.875rem;color:var(--muted)}
@media (max-width:40rem){.bars>span:nth-child(-n+${DAYS - NARROW_DAYS}){display:none}.bars>span:nth-child(n+${DAYS - NARROW_DAYS + 1}):nth-child(-n+${DAYS - NARROW_DAYS + 8})>.tip{left:0;transform:none}.bars{gap:3px}.response h3{flex-basis:100%}.readout{left:0;right:auto}.wide{display:none}.narrow{display:inline}.headline{margin:1.75rem 0 1.5rem}.headline svg{width:2.75rem;height:2.75rem}h1{font-size:1.375rem}}
@media (max-width:19rem){.scale>span{white-space:normal}}
`
