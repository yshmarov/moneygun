#!/usr/bin/env node
import { pathToFileURL } from 'node:url'
import { query, readConfig } from './query.mjs'

const usage = noticeHours => `Planned maintenance on the status page. Times are UTC and the summary is public.

  node scripts/uptime/maintenance.mjs                  list
  node scripts/uptime/maintenance.mjs announce 2026-12-20T03:00 2026-12-20T03:30 "Database upgrade"
  node scripts/uptime/maintenance.mjs cancel 3         only before it starts
  node scripts/uptime/maintenance.mjs --help

Announce at least ${noticeHours} hours ahead (MAINTENANCE_NOTICE_HOURS in wrangler.jsonc): those
minutes are then left out of the uptime figure and alerts are paused. With less
notice the status page still shows it, but downtime counts and alerts are sent.
To change a time, cancel and announce again. Nothing is emailed: tell your
users yourself when the maintenance affects them.

Needs CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID in the environment, or
\`npx wrangler login\`.`

export async function announce(query, [startsAt, endsAt, summary], { now = Date.now(), noticeHours } = {}) {
  const start = parse(startsAt)
  const end = parse(endsAt)
  if (end <= start) throw new Error('The end must be after the start.')
  if (start <= now) throw new Error('The start must be in the future.')
  if (!summary?.trim()) throw new Error('Say what the maintenance is, for example "Database upgrade".')

  const [{ id, announced_at }] = await query('INSERT INTO maintenance (starts_at, ends_at, summary) VALUES (?, ?, ?) RETURNING id, announced_at', [
    startsAt,
    endsAt,
    summary.trim()
  ])
  const excluded = start - Date.parse(`${announced_at}Z`) >= noticeHours * 3_600_000
  return `Announced as ${id}. ${
    excluded
      ? 'Its minutes are left out of the uptime figure and alerts are paused.'
      : `Less than ${noticeHours} hours' notice: the status page shows it, but downtime counts against the uptime figure and alerts are sent.`
  }`
}

export async function cancel(query, [id], now = Date.now()) {
  if (!/^\d+$/.test(id ?? '')) throw new Error('Give the number of the maintenance, as listed.')
  const rows = await query('DELETE FROM maintenance WHERE id = ? AND starts_at > ? RETURNING id', [
    Number(id),
    new Date(now).toISOString().slice(0, 16)
  ])
  if (!rows.length) throw new Error(`No upcoming maintenance ${id}. Maintenance that has started stays on record.`)
  return `Cancelled ${id}.`
}

function parse(minute) {
  const time = /^\d{4}-\d\d-\d\dT\d\d:\d\d$/.test(minute ?? '') ? Date.parse(`${minute}Z`) : NaN
  // Date.parse rolls 31 February over to March.
  if (Number.isNaN(time) || new Date(time).toISOString().slice(0, 16) !== minute) throw new Error(`Not a UTC time like 2026-12-20T03:00: ${minute}`)
  return time
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [command, ...args] = process.argv.slice(2)
  try {
    const { noticeHours } = readConfig().settings
    if (command === '--help' || command === '-h' || command === 'help') console.log(usage(noticeHours))
    else if (command === 'announce') console.log(await announce(query, args, { noticeHours }))
    else if (command === 'cancel') console.log(await cancel(query, args))
    else if (command) {
      console.error(`Unknown command "${command}".\n\n${usage(noticeHours)}`)
      process.exitCode = 1
    } else console.table(await query('SELECT id, starts_at, ends_at, summary, announced_at FROM maintenance ORDER BY starts_at DESC LIMIT 20'))
  } catch (error) {
    console.error(error.message)
    process.exitCode = 1
  }
}
