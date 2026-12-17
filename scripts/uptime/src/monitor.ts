// Probes each configured page every minute and the application's own /health
// every five, records each result in D1, and alerts after two failures in a row
// and again on recovery. Maintenance announced early enough is left out of the
// uptime figure and raises no alert. Messages name pages, status codes and check
// names, never people, so they are safe in a shared chat.

import { deliver, type Alerts } from './alerts.ts'
import { HEALTH, type Settings, type Surface } from './config.ts'

interface Statement {
  bind(...values: unknown[]): Statement
  run(): Promise<{ meta: { changes: number } }>
  first<T = Record<string, unknown>>(): Promise<T | null>
  all<T = Record<string, unknown>>(): Promise<{ results: T[] }>
}

export interface Database {
  prepare(sql: string): Statement
}

interface Probe {
  ok: boolean
  status: number | null
  durationMs: number
  detail: string
  failing?: string[]
}

interface Incident {
  id: number
  started_at: string
  detail: string | null
  alerted: number
}

const TIMEOUT_MS = 10_000
const RETENTION_DAYS = 400
const USER_AGENT = 'Moneygun-Uptime/1.0'

export async function monitor({
  db,
  settings,
  monitorToken,
  alerts,
  fetcher = fetch,
  scheduledTime
}: {
  db: Database
  settings: Settings
  monitorToken?: string
  alerts: Alerts
  fetcher?: typeof fetch
  scheduledTime: number
}) {
  const minute = new Date(scheduledTime).toISOString().slice(0, 16)
  const notify = (text: string) => deliver(fetcher, alerts, `${settings.appName}: ${text}`)
  const excluded = await plannedMaintenance(db, minute, settings.noticeHours)
  const labels = new Map<string, string>([
    [HEALTH, 'health checks'],
    ...settings.surfaces.map(surface => [surface.key, surface.name] as [string, string])
  ])
  // A failure during planned maintenance is no incident; a recovery still closes one.
  const record = async (target: string, probe: Probe) => {
    if (probe.ok || !excluded) await track(db, notify, labels.get(target) ?? target, target, minute, probe)
  }

  await Promise.all(
    settings.surfaces.map(async surface => {
      const probe = await probeSurface(fetcher, settings.baseUrl, surface)
      const { meta } = await db
        .prepare('INSERT INTO availability (minute, surface, ok, status, duration_ms, excluded) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING')
        .bind(minute, surface.key, probe.ok ? 1 : 0, probe.status, probe.durationMs, excluded ? 1 : 0)
        .run()
      if (meta.changes > 0) await record(surface.key, probe)
    })
  )

  // Without the token /health does not exist (it answers 404), so there is
  // nothing to ask: the pages are still watched.
  if (monitorToken && Number(minute.slice(-2)) % 5 === 0) {
    const probe = await probeHealth(fetcher, settings.baseUrl, monitorToken)
    const { meta } = await db
      .prepare('INSERT INTO health (minute, ok, status, failing) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING')
      .bind(minute, probe.ok ? 1 : 0, probe.status, probe.failing ? JSON.stringify(probe.failing) : null)
      .run()
    if (meta.changes > 0) await record(HEALTH, probe)
  }

  if (minute.endsWith('T03:30')) await prune(db, scheduledTime)
}

async function plannedMaintenance(db: Database, minute: string, noticeHours: number) {
  const row = await db
    .prepare(
      "SELECT 1 AS planned FROM maintenance WHERE starts_at <= ?1 AND ends_at > ?1 AND announced_at <= strftime('%Y-%m-%dT%H:%M', starts_at, '-' || ?2 || ' hours')"
    )
    .bind(minute, noticeHours)
    .first()
  return row !== null
}

async function probeSurface(fetcher: typeof fetch, baseUrl: string, surface: Surface): Promise<Probe> {
  return withRetry(async () => {
    const { response, durationMs } = await timedFetch(fetcher, baseUrl + surface.path, {})
    if (!response) return { ok: false, status: null, durationMs, detail: 'no response' }
    const probe = { ok: response.status < 400, status: response.status, durationMs, detail: `HTTP ${response.status}` }
    if (!surface.contains) {
      await response.body?.cancel().catch(() => {})
      return probe
    }
    // A redirect or an empty page is no outage by its status, but nobody can use it.
    if (probe.ok && !(await hasText(response, surface.contains))) return { ...probe, ok: false, detail: `${probe.detail} without the expected text` }
    return probe
  })
}

async function hasText(response: Response, text: string) {
  const html = await response.text().catch(() => '')
  return html.includes(text)
}

async function probeHealth(fetcher: typeof fetch, baseUrl: string, token: string): Promise<Probe> {
  return withRetry(async () => {
    const { response, durationMs } = await timedFetch(fetcher, `${baseUrl}/health`, { Authorization: `Bearer ${token}` })
    if (!response) return { ok: false, status: null, durationMs, detail: 'no response' }
    if (response.status === 401 || response.status === 404) {
      return {
        ok: false,
        status: response.status,
        durationMs,
        detail: `monitor misconfigured: HTTP ${response.status} from /health (token unset or wrong)`
      }
    }
    const body = (await response.json().catch(() => null)) as { failing?: unknown } | null
    const failing = Array.isArray(body?.failing) ? body.failing.map(String) : undefined
    if (response.ok) return { ok: true, status: response.status, durationMs, detail: 'ok', failing: [] }
    return {
      ok: false,
      status: response.status,
      durationMs,
      detail: failing?.length ? failing.join(', ') : `HTTP ${response.status}`,
      failing
    }
  })
}

async function withRetry(attempt: () => Promise<Probe>): Promise<Probe> {
  const first = await attempt()
  return first.ok ? first : attempt()
}

async function timedFetch(fetcher: typeof fetch, url: string, headers: Record<string, string>) {
  const started = Date.now()
  try {
    const response = await fetcher(url, {
      headers: { 'User-Agent': USER_AGENT, ...headers },
      redirect: 'manual',
      signal: AbortSignal.timeout(TIMEOUT_MS)
    })
    return { response, durationMs: Date.now() - started }
  } catch {
    return { response: null, durationMs: Date.now() - started }
  }
}

async function track(db: Database, notify: (text: string) => Promise<boolean>, label: string, target: string, minute: string, probe: Probe) {
  const open = await db
    .prepare('SELECT id, started_at, detail, alerted FROM incidents WHERE target = ? AND ended_at IS NULL')
    .bind(target)
    .first<Incident>()

  if (probe.ok) {
    if (!open) return
    await db.prepare('UPDATE incidents SET ended_at = ? WHERE id = ?').bind(minute, open.id).run()
    if (open.alerted)
      await notify(`${label} ${target === HEALTH ? 'passing again' : 'back up'} after ${minutesBetween(open.started_at, minute)} min.`)
    return
  }

  if (!open) {
    const recent = await recentResults(db, target)
    if (recent.length < 2 || recent.some(row => row.ok || row.excluded)) return
    const startedAt = recent[recent.length - 1].minute
    // No row comes back when another run opened the incident first.
    const incident = await db
      .prepare('INSERT INTO incidents (target, started_at, detail) VALUES (?, ?, ?) ON CONFLICT DO NOTHING RETURNING id')
      .bind(target, startedAt, probe.detail)
      .first<{ id: number }>()
    if (incident && (await notify(downText(label, target, startedAt, probe.detail)))) {
      await db.prepare('UPDATE incidents SET alerted = 1 WHERE id = ?').bind(incident.id).run()
    }
    return
  }

  if (!open.alerted) {
    if (await notify(downText(label, target, open.started_at, probe.detail))) {
      await db.prepare('UPDATE incidents SET alerted = 1, detail = ? WHERE id = ?').bind(probe.detail, open.id).run()
    }
  } else if (target === HEALTH && probe.detail !== open.detail) {
    await db.prepare('UPDATE incidents SET detail = ? WHERE id = ?').bind(probe.detail, open.id).run()
    await notify(`${label} still failing, now ${probe.detail}.`)
  }
}

async function recentResults(db: Database, target: string) {
  const query =
    target === HEALTH
      ? db.prepare('SELECT minute, ok, 0 AS excluded FROM health ORDER BY minute DESC LIMIT 2')
      : db.prepare('SELECT minute, ok, excluded FROM availability WHERE surface = ? ORDER BY minute DESC LIMIT 2').bind(target)
  return (await query.all<{ minute: string; ok: number; excluded: number }>()).results
}

function downText(label: string, target: string, startedAt: string, detail: string) {
  return `${label} ${target === HEALTH ? 'failing' : 'DOWN'} since ${startedAt.slice(11)} UTC: ${detail}.`
}

function minutesBetween(from: string, to: string) {
  return Math.round((Date.parse(`${to}Z`) - Date.parse(`${from}Z`)) / 60_000)
}

async function prune(db: Database, now: number) {
  const cutoff = new Date(now - RETENTION_DAYS * 86_400_000).toISOString().slice(0, 16)
  await db.prepare('DELETE FROM availability WHERE minute < ?').bind(cutoff).run()
  await db.prepare('DELETE FROM health WHERE minute < ?').bind(cutoff).run()
  await db.prepare('DELETE FROM incidents WHERE ended_at < ?').bind(cutoff).run()
  await db.prepare('DELETE FROM response_times WHERE slot < ?').bind(cutoff).run()
  await db.prepare('DELETE FROM maintenance WHERE ends_at < ?').bind(cutoff).run()
  await db.prepare('DELETE FROM daily WHERE day < ?').bind(cutoff.slice(0, 10)).run()
}
