// Behind /p/e on the website (website/functions/p/e.ts). The script served at
// /p/s.js posts page views, events and reading-time reports here, and each one
// becomes a row in the D1 database bound as ANALYTICS. Nothing is forwarded to
// another service. docs/analytics.md describes what is stored and why.
const RETENTION_YEARS = 2

// Reports are a few hundred bytes. Anything bigger is not from the script.
const MAX_BODY_BYTES = 8 * 1024

const BOT_AGENT = /bot|crawl|spider|slurp|headless|lighthouse|python|curl|wget|httpclient|axios|go-http|java\/|okhttp|node-fetch|scrapy|phantom/i

export interface Env {
  ANALYTICS?: D1Database
}

interface Context {
  request: Request
  env: Env
  waitUntil: (promise: Promise<unknown>) => void
}

// The visitor gets the same quick answer whether the database is bound, down or
// missing: measuring must never break or slow a page.
export async function collect({ request, env, waitUntil }: Context): Promise<Response> {
  if (request.method !== 'POST') return new Response(null, { status: 405, headers: { allow: 'POST' } })

  // The script already stays quiet for these visitors; this covers other senders.
  if (request.headers.get('dnt') === '1' || request.headers.get('sec-gpc') === '1') return new Response(null, { status: 204 })

  const body = await request.text()
  if (body.length > MAX_BODY_BYTES) return new Response(null, { status: 413 })

  if (env.ANALYTICS && body) {
    waitUntil(record(env.ANALYTICS, request, body).catch(error => console.error('analytics: D1 write failed', error)))
  }

  return new Response(null, { status: 202 })
}

export async function record(db: D1Database, request: Request, body: string, now = new Date()): Promise<void> {
  const row = hit(request, body, now)
  const reading = row ? null : engagement(request, body, now)
  const entry = row || reading
  if (!entry) return

  const ip = request.headers.get('cf-connecting-ip')
  const visitor = ip
    ? await visitorHash(await dailySalt(db, entry.site, entry.at.slice(0, 10)), entry.site, ip, request.headers.get('user-agent') || '')
    : null

  if (reading) {
    await db
      .prepare('INSERT INTO engagements (at, site, path, visitor, scroll_depth, engaged_ms, bot_agent) VALUES (?, ?, ?, ?, ?, ?, ?)')
      .bind(reading.at, reading.site, reading.path, visitor, reading.scroll_depth, reading.engaged_ms, reading.bot_agent)
      .run()
    return
  }
  if (!row) return

  await db
    .prepare(
      `INSERT INTO hits (at, site, name, path, referrer, utm_source, utm_medium, utm_campaign, props, country, region, city, asn, network, device, os, browser, visitor, bot_agent)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      row.at,
      row.site,
      row.name,
      row.path,
      row.referrer,
      row.utm_source,
      row.utm_medium,
      row.utm_campaign,
      row.props,
      row.country,
      row.region,
      row.city,
      row.asn,
      row.network,
      row.device,
      row.os,
      row.browser,
      visitor,
      row.bot_agent
    )
    .run()
}

// Rows are read by people and by AI assistants, so nothing here identifies a
// visitor: no IP, no user-agent string, no query string beyond campaign tags,
// and only the referring host.
export function hit(request: Request, body: string, now: Date) {
  const payload = parse(body)
  if (!payload) return null

  const name = typeof payload.n === 'string' ? payload.n.trim().slice(0, 120) : ''
  // Engagement reports are not visits; engagement() stores them apart.
  if (!name || name === 'engagement') return null

  const site = new URL(request.url).hostname
  const page = parseUrl(payload.u)
  if (!page || page.hostname !== site) return null

  const agent = request.headers.get('user-agent') || ''
  const cf = (request as any).cf || {}

  return {
    at: now.toISOString().replace(/\.\d{3}Z$/, 'Z'),
    site,
    name,
    path: page.pathname.slice(0, 500),
    referrer: referrerHost(payload.r, site),
    utm_source: tag(page, 'utm_source'),
    utm_medium: tag(page, 'utm_medium'),
    utm_campaign: tag(page, 'utm_campaign'),
    props: props(payload.p),
    country: typeof cf.country === 'string' ? cf.country : null,
    region: typeof cf.region === 'string' ? cf.region.slice(0, 120) : null,
    city: typeof cf.city === 'string' ? cf.city.slice(0, 120) : null,
    asn: Number.isInteger(cf.asn) ? cf.asn : null,
    network: typeof cf.asOrganization === 'string' ? cf.asOrganization.slice(0, 120) : null,
    device: device(agent),
    os: os(agent),
    browser: browser(agent),
    bot_agent: !agent || BOT_AGENT.test(agent) ? 1 : 0
  }
}

// The script reports when a visitor hides or leaves a page: milliseconds of
// attention since its previous report, and the deepest scroll so far. One page
// view can report several times, so time on page is the sum and scroll depth
// the maximum.
export function engagement(request: Request, body: string, now: Date) {
  const payload = parse(body)
  if (payload?.n !== 'engagement') return null

  const site = new URL(request.url).hostname
  const page = parseUrl(payload.u)
  if (!page || page.hostname !== site) return null

  const scroll = Number.isFinite(payload.sd) ? Math.round(payload.sd) : null
  const ms = Number.isFinite(payload.e) ? Math.round(payload.e) : null
  const scrollDepth = scroll !== null && scroll >= 0 && scroll <= 100 ? scroll : null
  const engagedMs = ms !== null && ms >= 0 ? Math.min(ms, 30 * 60 * 1000) : null
  if (scrollDepth === null && engagedMs === null) return null

  const agent = request.headers.get('user-agent') || ''
  return {
    at: now.toISOString().replace(/\.\d{3}Z$/, 'Z'),
    site,
    path: page.pathname.slice(0, 500),
    scroll_depth: scrollDepth,
    engaged_ms: engagedMs,
    bot_agent: !agent || BOT_AGENT.test(agent) ? 1 : 0
  }
}

function parse(body: string): any {
  try {
    const payload = JSON.parse(body)
    return payload && typeof payload === 'object' ? payload : null
  } catch {
    return null
  }
}

function parseUrl(value: unknown): URL | null {
  if (typeof value !== 'string') return null
  try {
    const url = new URL(value)
    return url.protocol === 'https:' || url.protocol === 'http:' ? url : null
  } catch {
    return null
  }
}

function referrerHost(value: unknown, site: string): string | null {
  const url = parseUrl(value)
  if (!url) return null
  const host = url.hostname.replace(/^www\./, '')
  return host === site ? null : host.slice(0, 120)
}

function tag(page: URL, key: string): string | null {
  const value = page.searchParams.get(key)?.trim()
  return value ? value.slice(0, 100) : null
}

// Outbound-link and download events carry the clicked href in `url`; its query
// string can hold anything, so only the address is kept.
function props(value: unknown): string | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  const entries = Object.entries(value)
    .slice(0, 20)
    .filter(([, v]) => typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean')
    .map(([k, v]) => [k.slice(0, 50), typeof v === 'string' ? propValue(v) : v])
  return entries.length ? JSON.stringify(Object.fromEntries(entries)) : null
}

function propValue(value: string): string {
  const url = parseUrl(value)
  return (url ? `${url.origin}${url.pathname}` : value).slice(0, 300)
}

function device(agent: string): string {
  if (/ipad|tablet/i.test(agent)) return 'tablet'
  if (/mobi|iphone|android/i.test(agent)) return 'mobile'
  return 'desktop'
}

function os(agent: string): string {
  if (/windows/i.test(agent)) return 'Windows'
  if (/iphone|ipad|ipod/i.test(agent)) return 'iOS'
  if (/android/i.test(agent)) return 'Android'
  if (/cros/i.test(agent)) return 'ChromeOS'
  if (/mac os x|macintosh/i.test(agent)) return 'macOS'
  if (/linux/i.test(agent)) return 'Linux'
  return 'Other'
}

function browser(agent: string): string {
  if (/edg\//i.test(agent)) return 'Edge'
  if (/opr\/|opera/i.test(agent)) return 'Opera'
  if (/samsungbrowser/i.test(agent)) return 'Samsung Internet'
  if (/firefox|fxios/i.test(agent)) return 'Firefox'
  if (/chrome|crios|chromium/i.test(agent)) return 'Chrome'
  if (/safari/i.test(agent)) return 'Safari'
  return 'Other'
}

// One random salt per UTC day, deleted once the day is over, so a hash counts
// a visitor within a day without storing the IP address. D1's point-in-time recovery
// can still restore a deleted salt for a while.
//
// Pages Functions have no cron, so the two-year retention is enforced here, on
// the next hit that reaches the database.
async function dailySalt(db: D1Database, site: string, day: string): Promise<string> {
  const expired = `${Number(day.slice(0, 4)) - RETENTION_YEARS}${day.slice(4)}`
  const [, , , , current] = await db.batch([
    db.prepare('INSERT OR IGNORE INTO salts (day, salt) VALUES (?, ?)').bind(day, randomHex()),
    db.prepare('DELETE FROM salts WHERE day < ?').bind(day),
    db.prepare('DELETE FROM hits WHERE site = ? AND at < ?').bind(site, expired),
    db.prepare('DELETE FROM engagements WHERE site = ? AND at < ?').bind(site, expired),
    db.prepare('SELECT salt FROM salts WHERE day = ?').bind(day)
  ])
  return (current.results[0] as { salt: string }).salt
}

async function visitorHash(salt: string, site: string, ip: string, agent: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${salt}|${site}|${ip}|${agent}`))
  return [...new Uint8Array(digest).slice(0, 8)].map(byte => byte.toString(16).padStart(2, '0')).join('')
}

function randomHex(): string {
  return [...crypto.getRandomValues(new Uint8Array(16))].map(byte => byte.toString(16).padStart(2, '0')).join('')
}
