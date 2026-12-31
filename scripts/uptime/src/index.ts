import { parseSettings, type RawSettings } from './config.ts'
import { type Alerts, type Mailer } from './alerts.ts'
import { monitor } from './monitor.ts'
import { FEED_PATH, loadStatus, renderFeed, renderStatus } from './status.ts'

// The `vars`, secrets and bindings declared in wrangler.jsonc.
interface Env extends RawSettings {
  DB: D1Database
  UPTIME_MONITOR_TOKEN?: string
  ALERT_WEBHOOK_URL?: string
  ALERT_EMAIL_TO?: string
  ALERT_EMAIL_FROM?: string
  // Optional: uncomment `send_email` in wrangler.jsonc to alert by email.
  ALERT_EMAIL?: { send(message: { to: string; from: string; subject: string; text: string }): Promise<unknown> }
}

const HEADERS = {
  'Content-Type': 'text/html; charset=utf-8',
  'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff'
}

export default {
  async scheduled(controller, env) {
    const settings = parseSettings(env)
    await monitor({
      db: env.DB,
      settings,
      monitorToken: env.UPTIME_MONITOR_TOKEN,
      alerts: alertsFor(env, settings.appName),
      scheduledTime: controller.scheduledTime
    })
  },

  async fetch(request, env, ctx) {
    const url = new URL(request.url)
    const feed = url.pathname === FEED_PATH
    if (url.pathname !== '/' && !feed) return new Response('Not found', { status: 404 })
    if (request.method !== 'GET' && request.method !== 'HEAD') return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } })

    // One D1 read a minute per address at most, however often it is loaded. Browsers
    // get no-cache: the zone's browser cache TTL would stretch a max-age to hours.
    // The Cache API only stores on a custom domain, not on workers.dev.
    const cache = caches.default
    const key = new Request(url.origin + url.pathname, { method: 'GET' })
    let response = await cache.match(key)
    if (!response) {
      const status = await loadStatus(env.DB, Date.now(), parseSettings(env))
      response = new Response(feed ? renderFeed(status, url.origin) : renderStatus(status), {
        headers: { ...HEADERS, ...(feed && { 'Content-Type': 'application/atom+xml; charset=utf-8' }), 'Cache-Control': 'public, max-age=60' }
      })
      ctx.waitUntil(cache.put(key, response.clone()))
    }
    const browser = new Response(response.body, response)
    browser.headers.set('Cache-Control', 'no-cache')
    return browser
  }
} satisfies ExportedHandler<Env>

function alertsFor(env: Env, appName: string): Alerts {
  return { appName, webhookUrl: env.ALERT_WEBHOOK_URL || undefined, mailer: mailerFor(env) }
}

// Cloudflare's send_email binding sends from a sender domain onboarded to Email
// Service, to a recipient its plan allows.
function mailerFor(env: Env): Mailer | undefined {
  const { ALERT_EMAIL: binding, ALERT_EMAIL_TO: to, ALERT_EMAIL_FROM: from } = env
  if (!binding || !to || !from) return undefined
  return { to, from, send: message => binding.send(message) }
}
