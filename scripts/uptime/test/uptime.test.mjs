import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { DatabaseSync } from 'node:sqlite'
import { monitor } from '../src/monitor.ts'
import { parseSettings, DEFAULT_PROBES, MAX_PROBES } from '../src/config.ts'
import { loadStatus, renderFeed, renderStatus, allowedDownMinutes } from '../src/status.ts'
import { summarize } from '../report.mjs'
import { announce, cancel } from '../maintenance.mjs'
import { bind, parseJsonc, readConfig } from '../query.mjs'
import { placeholders } from '../check-config.mjs'

const migrations = new URL('../migrations/', import.meta.url)
const schema = readdirSync(migrations)
  .sort()
  .map(file => readFileSync(new URL(file, migrations), 'utf8'))
  .join('\n')

const WEBHOOK = 'https://hooks.example.com/services/secret-path'
const PROBES = [
  { name: 'Home page', path: '/', about: 'Where visitors arrive.' },
  { name: 'Sign-in page', path: '/session/new', contains: 'action="/session"' }
]
const settings = parseSettings({ APP_NAME: 'Acme', BASE_URL: 'https://app.test', PROBES })
const alerts = { appName: 'Acme', webhookUrl: WEBHOOK }
const run = (db, fetcher, minute, extra = {}) =>
  monitor({ db, settings, monitorToken: 'monitor-token', alerts, fetcher, scheduledTime: at(minute), ...extra })

// The D1 surface monitor.ts uses, over a real SQLite database running the real migration.
function d1() {
  const sqlite = new DatabaseSync(':memory:')
  sqlite.exec(schema)
  const statement = (sql, args = []) => ({
    bind: (...values) => statement(sql, values),
    run: async () => ({ meta: { changes: sqlite.prepare(sql).run(...args).changes } }),
    first: async () => sqlite.prepare(sql).get(...args) ?? null,
    all: async () => ({ results: sqlite.prepare(sql).all(...args) })
  })
  return { sqlite, prepare: sql => statement(sql) }
}

// Answers each probe from `state` and records what reached the webhook.
function network(state) {
  const sent = []
  const fetcher = async (url, init = {}) => {
    if (url === WEBHOOK) {
      sent.push(JSON.parse(init.body))
      return new Response('ok', { status: state.webhook ?? 200 })
    }
    const path = new URL(url).pathname
    if (path === '/health') {
      if (init.headers.Authorization !== 'Bearer monitor-token') return new Response('', { status: 401 })
      const failing = state.failing ?? []
      return Response.json({ status: failing.length ? 'error' : 'ok', failing }, { status: failing.length ? 503 : 200 })
    }
    const signIn = path === '/session/new'
    const status = signIn ? state.signIn : path === '/pricing' ? state.pricing : state.home
    if (status === 'timeout') throw new Error('timed out')
    return new Response(signIn ? (state.page ?? '<form action="/session" method="post">') : '', { status: status ?? 200 })
  }
  return { fetcher, sent }
}

const at = minute => Date.parse(`2026-12-07T${minute}:00Z`)
const rows = (db, sql) =>
  db.sqlite
    .prepare(sql)
    .all()
    .map(r => ({ ...r }))

test('a healthy minute is recorded for every page and sends nothing', async () => {
  const db = d1()
  const { fetcher, sent } = network({})

  await run(db, fetcher, '10:01')

  assert.deepEqual(rows(db, 'SELECT surface, ok, status FROM availability ORDER BY surface'), [
    { surface: 'home-page', ok: 1, status: 200 },
    { surface: 'sign-in-page', ok: 1, status: 200 }
  ])
  assert.equal(sent.length, 0)
})

test('two failed minutes raise one alert, and recovery reports the length', async () => {
  const db = d1()
  const state = { home: 502 }
  const { fetcher, sent } = network(state)

  await run(db, fetcher, '10:01')
  assert.equal(sent.length, 0, 'one failed minute is not an outage yet')

  await run(db, fetcher, '10:02')
  await run(db, fetcher, '10:03')
  assert.deepEqual(sent, [{ text: 'Acme: Home page DOWN since 10:01 UTC: HTTP 502.' }])

  state.home = 200
  await run(db, fetcher, '10:04')
  assert.equal(sent[1].text, 'Acme: Home page back up after 3 min.')
  assert.deepEqual(rows(db, 'SELECT target, started_at, ended_at FROM incidents'), [
    { target: 'home-page', started_at: '2026-12-07T10:01', ended_at: '2026-12-07T10:04' }
  ])
})

test('a page without its expected text is down, whatever its status', async () => {
  const db = d1()
  const { fetcher, sent } = network({ page: '<form action="/other" method="get">' })

  for (const minute of ['10:01', '10:02']) await run(db, fetcher, minute)

  assert.equal(sent[0].text, 'Acme: Sign-in page DOWN since 10:01 UTC: HTTP 200 without the expected text.')
})

test('a redirect is up, because the page answered', async () => {
  const db = d1()
  const { fetcher, sent } = network({ home: 302 })

  for (const minute of ['10:01', '10:02']) await run(db, fetcher, minute)

  assert.equal(sent.length, 0)
  assert.equal(rows(db, "SELECT count(*) AS n FROM availability WHERE surface = 'home-page' AND ok = 1")[0].n, 2)
})

test('an alert the webhook refused is sent again the next minute', async () => {
  const db = d1()
  const state = { signIn: 'timeout', webhook: 500 }
  const { fetcher, sent } = network(state)

  await run(db, fetcher, '10:01')
  await run(db, fetcher, '10:02')
  assert.equal(rows(db, 'SELECT alerted FROM incidents')[0].alerted, 0)

  state.webhook = 200
  await run(db, fetcher, '10:03')
  assert.equal(sent.at(-1).text, 'Acme: Sign-in page DOWN since 10:01 UTC: no response.')
  assert.equal(rows(db, 'SELECT alerted FROM incidents')[0].alerted, 1)
})

test('email takes over when the webhook is unset or refuses, and either delivers the alert', async () => {
  const mails = []
  const mailer = { to: 'ops@example.com', from: 'status@example.com', send: async mail => void mails.push(mail) }

  const unset = d1()
  for (const minute of ['10:01', '10:02']) await run(unset, network({ home: 502 }).fetcher, minute, { alerts: { appName: 'Acme', mailer } })
  assert.deepEqual(mails, [
    { to: 'ops@example.com', from: 'status@example.com', subject: 'Acme status alert', text: 'Acme: Home page DOWN since 10:01 UTC: HTTP 502.' }
  ])
  assert.equal(rows(unset, 'SELECT alerted FROM incidents')[0].alerted, 1)

  const refused = d1()
  const { fetcher, sent } = network({ home: 502, webhook: 500 })
  for (const minute of ['10:01', '10:02']) await run(refused, fetcher, minute, { alerts: { ...alerts, mailer } })
  assert.equal(sent.length, 1)
  assert.equal(mails.length, 2)
  assert.equal(rows(refused, 'SELECT alerted FROM incidents')[0].alerted, 1)

  const failing = d1()
  const broken = { ...mailer, send: async () => Promise.reject(new Error('rejected')) }
  for (const minute of ['10:01', '10:02']) await run(failing, network({ home: 502 }).fetcher, minute, { alerts: { appName: 'Acme', mailer: broken } })
  assert.equal(rows(failing, 'SELECT alerted FROM incidents')[0].alerted, 0)
})

test('a trigger that fires twice for one minute records and alerts once', async () => {
  const db = d1()
  const { fetcher, sent } = network({ home: 503 })

  for (const minute of ['10:01', '10:02', '10:02']) await run(db, fetcher, minute)

  assert.equal(rows(db, "SELECT count(*) AS n FROM availability WHERE surface = 'home-page'")[0].n, 2)
  assert.equal(sent.length, 1)
})

test('failing health checks alert by name and never count as downtime', async () => {
  const db = d1()
  const state = { failing: ['Database can perform a simple query'] }
  const { fetcher, sent } = network(state)

  for (const minute of ['10:00', '10:01', '10:05']) await run(db, fetcher, minute)

  assert.equal(rows(db, 'SELECT count(*) AS n FROM health')[0].n, 2, 'health runs every five minutes')
  assert.equal(rows(db, 'SELECT count(*) AS n FROM availability WHERE ok = 0')[0].n, 0)
  assert.deepEqual(sent, [{ text: 'Acme: health checks failing since 10:00 UTC: Database can perform a simple query.' }])

  state.failing = ['Cache is accessible and functioning']
  await run(db, fetcher, '10:10')
  assert.equal(sent[1].text, 'Acme: health checks still failing, now Cache is accessible and functioning.')
})

test('a wrong monitor token reads as misconfiguration, not as failing checks', async () => {
  const db = d1()
  const { fetcher, sent } = network({})

  for (const minute of ['10:00', '10:05']) await run(db, fetcher, minute, { monitorToken: 'stale' })

  assert.match(sent[0].text, /monitor misconfigured: HTTP 401 from \/health/)
})

test('without a monitor token the pages are still watched and /health is not asked', async () => {
  const db = d1()
  const { fetcher } = network({ failing: ['anything'] })

  await run(db, fetcher, '10:00', { monitorToken: undefined })

  assert.equal(rows(db, 'SELECT count(*) AS n FROM health')[0].n, 0)
  assert.equal(rows(db, 'SELECT count(*) AS n FROM availability')[0].n, 2)
})

test('no message carries a token or the webhook address', async () => {
  const db = d1()
  const { fetcher, sent } = network({ home: 500, failing: ['Cache is accessible and functioning'] })

  for (const minute of ['10:00', '10:05']) await run(db, fetcher, minute)

  assert.ok(sent.length > 0)
  for (const message of sent) assert.doesNotMatch(message.text, /monitor-token|secret-path|hooks\.example/)
})

test('any number of configured pages is measured and reported on, not just two', async () => {
  const three = parseSettings({
    BASE_URL: 'https://app.test',
    PROBES: [...PROBES, { name: 'Pricing', path: '/pricing' }]
  })
  const db = d1()
  const { fetcher } = network({ home: 502 })
  for (const minute of ['10:01', '10:02']) await monitor({ db, settings: three, alerts, fetcher, scheduledTime: at(minute) })

  const html = renderStatus(await loadStatus(db, at('10:03'), three))
  assert.match(html, /Home page is unavailable/)
  assert.match(html, /<h2 id="surface-pricing">Pricing<\/h2>\n<span class="state up">Operational/)

  const report = await summarize(async sql => db.sqlite.prepare(sql).all(), '2026-12', at('10:03'), 3)
  assert.deepEqual(
    report.rows.map(r => [r.name, r.measured, r.uptime]),
    [
      ['home-page', 2, '0.000%'],
      ['pricing', 2, '100.000%'],
      ['sign-in-page', 2, '100.000%'],
      ['all together', 2, '0.000%']
    ]
  )
})

test('the monthly report counts measured minutes, uptime per page and outages', async () => {
  const db = d1()
  for (const minute of ['10:01', '10:02', '10:03']) await run(db, network({ signIn: 500 }).fetcher, minute)
  await run(db, network({}).fetcher, '10:04')

  const query = async sql => db.sqlite.prepare(sql).all()
  const report = await summarize(query, '2026-12', Date.parse('2026-12-01T01:00:00Z'), 2)

  assert.equal(report.minutes, 60)
  assert.deepEqual(
    report.rows.map(r => ({ ...r })),
    [
      { name: 'home-page', measured: 4, maintenance: 0, coverage: '6.667%', uptime: '100.000%' },
      { name: 'sign-in-page', measured: 4, maintenance: 0, coverage: '6.667%', uptime: '25.000%' },
      { name: 'all together', measured: 4, maintenance: 0, coverage: '6.667%', uptime: '25.000%' }
    ]
  )
  assert.deepEqual(
    report.incidents.map(r => ({ ...r })),
    [{ target: 'sign-in-page', started_at: '2026-12-07T10:01', ended_at: '2026-12-07T10:04' }]
  )
  await assert.rejects(summarize(query, '2026-13'), /Not a month/)
})

test('daily totals count every measured minute once, and a failed one as not up', async () => {
  const db = d1()
  const state = { signIn: 503 }
  const { fetcher } = network(state)

  await run(db, fetcher, '10:01')
  await run(db, fetcher, '10:01')
  state.signIn = 200
  await run(db, fetcher, '10:02')

  assert.deepEqual(rows(db, 'SELECT surface, measured, up FROM daily ORDER BY surface'), [
    { surface: 'home-page', measured: 2, up: 2 },
    { surface: 'sign-in-page', measured: 2, up: 1 }
  ])
})

test('the status page shows an ongoing outage and nothing from the health checks', async () => {
  const db = d1()
  const state = { home: 502, failing: ['Latest backup is less than 36 hours old'] }
  const { fetcher } = network(state)

  for (const minute of ['10:00', '10:01', '10:02']) await run(db, fetcher, minute)
  const html = renderStatus(await loadStatus(db, at('10:03'), settings))

  assert.match(html, /Home page is unavailable/)
  assert.match(html, /Unavailable since 7 Dec 2026, 10:00/)
  assert.match(html, /since 7 Dec 2026, 10:00, ongoing \(3 min\)/)
  assert.match(html, /<h2 id="surface-sign-in-page">Sign-in page<\/h2>\n<span class="state up">Operational/)
  assert.match(html, /<title>Acme status<\/title>/)
  assert.match(html, /Where visitors arrive\./)
  assert.match(html, /0% uptime since 7 Dec 2026/)
  assert.doesNotMatch(html, /backup|health/i)
})

test('when every page is down the headline says so', async () => {
  const db = d1()
  const { fetcher } = network({ home: 502, signIn: 502 })

  for (const minute of ['10:00', '10:01']) await run(db, fetcher, minute)

  assert.match(renderStatus(await loadStatus(db, at('10:02'), settings)), /All services are unavailable/)
})

test('an empty or silent monitor reads as delayed, not as operational', async () => {
  const db = d1()
  const { fetcher } = network({})

  await run(db, fetcher, '10:00')
  const html = renderStatus(await loadStatus(db, at('10:30'), settings))

  assert.match(html, /Monitoring data is delayed/)
  assert.match(html, /<span class="state stale">No recent data<\/span>/)
  assert.doesNotMatch(html, /Operational/)
  assert.match(html, /100% uptime since 7 Dec 2026/)
  assert.match(renderStatus(await loadStatus(d1(), at('10:00'), settings)), /No measurements yet/)
})

test('a day turns red only past the target minutes, however little of it is measured', async () => {
  assert.equal(allowedDownMinutes(99.5), 7)
  assert.equal(allowedDownMinutes(99.9), 1)
  assert.equal(allowedDownMinutes(100), 0)

  const db = d1()
  const insert = db.sqlite.prepare("INSERT INTO daily (day, surface, measured, up) VALUES (?, 'home-page', ?, ?)")
  insert.run('2026-12-05', 1440, 1433)
  insert.run('2026-12-06', 1440, 1432)
  insert.run('2026-12-07', 30, 29)

  const html = renderStatus(await loadStatus(db, at('00:30'), settings))

  assert.match(html, /class="brief" tabindex="-1"><span class="tip"><strong>5 Dec 2026<\/strong>7 min down/)
  assert.match(html, /class="down" tabindex="-1"><span class="tip"><strong>6 Dec 2026<\/strong>8 min down/)
  assert.match(html, /class="brief" tabindex="-1"><span class="tip"><strong>7 Dec 2026<\/strong>1 min down/)
  assert.match(html, /Up to 7 min down/)
})

const plan = (db, announcedAt, startsAt, endsAt, summary = 'Database upgrade') =>
  db.sqlite
    .prepare('INSERT INTO maintenance (announced_at, starts_at, ends_at, summary) VALUES (?, ?, ?, ?)')
    .run(announcedAt, startsAt, endsAt, summary)

test('maintenance announced early enough raises no alert and stays out of every uptime figure', async () => {
  const db = d1()
  plan(db, '2026-12-05T10:01', '2026-12-07T10:01', '2026-12-07T10:06')
  const state = { home: 502, signIn: 502, failing: ['Database can perform a simple query'] }
  const { fetcher, sent } = network(state)

  for (const minute of ['10:01', '10:02', '10:05']) await run(db, fetcher, minute)
  const during = renderStatus(await loadStatus(db, at('10:05'), settings))
  Object.assign(state, { home: 200, signIn: 200, failing: [] })
  await run(db, fetcher, '10:06')

  assert.equal(sent.length, 0)
  assert.match(during, /Planned maintenance is in progress/)
  assert.match(during, /Under maintenance/)
  const after = renderStatus(await loadStatus(db, at('10:07'), settings))
  assert.match(after, /100% uptime since 7 Dec 2026/)
  assert.match(after, /Maintenance in the past 90 days[\s\S]*Database upgrade[\s\S]*7 Dec 2026, 10:01 to 10:06 \(5 min\)/)

  const report = await summarize(async sql => db.sqlite.prepare(sql).all(), '2026-12', at('10:07'), 2)
  for (const row of report.rows) assert.deepEqual([row.measured, row.maintenance, row.uptime], [1, 3, '100.000%'])
})

test('maintenance announced later than the notice period is shown, but counts and alerts', async () => {
  const db = d1()
  plan(db, '2026-12-05T10:02', '2026-12-07T10:01', '2026-12-07T10:06')
  const { fetcher, sent } = network({ home: 502 })

  for (const minute of ['10:01', '10:02']) await run(db, fetcher, minute)

  assert.equal(sent.length, 1)
  const html = renderStatus(await loadStatus(db, at('10:03'), settings))
  assert.match(html, /Home page is unavailable/)
  assert.match(html, /Database upgrade/)
})

test('the notice period is configurable', async () => {
  const day = parseSettings({ BASE_URL: 'https://app.test', PROBES, MAINTENANCE_NOTICE_HOURS: 24 })
  const db = d1()
  plan(db, '2026-12-06T10:00', '2026-12-07T10:01', '2026-12-07T10:06')
  const { fetcher, sent } = network({ home: 502 })

  for (const minute of ['10:01', '10:02']) await monitor({ db, settings: day, alerts, fetcher, scheduledTime: at(minute) })

  assert.equal(sent.length, 0, '24 hours of notice is enough when the setting says 24')
  const html = renderStatus(await loadStatus(db, at('10:03'), day))
  assert.match(html, /announced here at least 24 hours ahead/)
})

test('maintenance that overruns is an outage from its planned end', async () => {
  const db = d1()
  plan(db, '2026-12-01T00:00', '2026-12-07T10:02', '2026-12-07T10:04')
  const { fetcher, sent } = network({ signIn: 502 })

  for (const minute of ['10:01', '10:02', '10:03', '10:04']) await run(db, fetcher, minute)
  assert.equal(sent.length, 0)
  await run(db, fetcher, '10:05')

  assert.equal(sent[0].text, 'Acme: Sign-in page DOWN since 10:04 UTC: HTTP 502.')
})

test('announcing says whether the notice is long enough, and only upcoming maintenance can be cancelled', async () => {
  const db = d1()
  const query = async (sql, params = []) => db.sqlite.prepare(sql).all(...params)
  const minute = hours => new Date(Date.now() + hours * 3_600_000).toISOString().slice(0, 16)
  const options = { noticeHours: 48 }

  assert.match(await announce(query, [minute(49), minute(50), 'Database upgrade'], options), /left out of the uptime figure/)
  assert.match(await announce(query, [minute(24), minute(25), 'Database upgrade'], options), /Less than 48 hours' notice/)
  assert.match(await announce(query, [minute(24), minute(25), 'Database upgrade'], { noticeHours: 12 }), /left out of the uptime figure/)
  await assert.rejects(announce(query, [minute(-2), minute(1), 'Database upgrade'], options), /future/)
  await assert.rejects(announce(query, ['2027-02-31T03:00', '2027-03-04T03:00', 'Database upgrade'], options), /Not a UTC time/)

  assert.equal(await cancel(query, ['1']), 'Cancelled 1.')
  await assert.rejects(cancel(query, ['2'], Date.now() + 24.5 * 3_600_000), /stays on record/)
  await assert.rejects(cancel(query, ['1 OR 1=1']), /number/)
})

test('the response chart averages answered checks and leaves failed ones out', async () => {
  const db = d1()
  const insert = db.sqlite.prepare("INSERT INTO availability (minute, surface, ok, duration_ms) VALUES (?, 'home-page', ?, ?)")
  insert.run('2026-12-07T10:01', 1, 100)
  insert.run('2026-12-07T10:02', 1, 300)
  insert.run('2026-12-07T10:03', 0, 10_000)

  const html = renderStatus(await loadStatus(db, at('10:05'), settings))

  assert.match(html, /200 ms on average/)
  assert.match(html, /<span class="readout">10:00 UTC: <strong>200 ms<\/strong><\/span>/)
})

test('the feed carries outages and planned maintenance, and an outage entry updates when it ends', async () => {
  const db = d1()
  const state = { home: 502 }
  const { fetcher } = network(state)
  plan(db, '2026-12-07T09:00', '2026-12-10T03:00', '2026-12-10T03:30', 'Database <upgrade>')

  for (const minute of ['10:00', '10:01', '10:02']) await run(db, fetcher, minute)
  const ongoing = renderFeed(await loadStatus(db, at('10:03'), settings), 'https://status.test')

  assert.match(ongoing, /<title>Home page: unavailable<\/title>/)
  assert.match(ongoing, /<updated>2026-12-07T10:00:00Z<\/updated>/)
  assert.match(ongoing, /<title>Planned maintenance: Database &#60;upgrade&#62;<\/title>/)
  assert.match(ongoing, /10 Dec 2026, 03:00 to 03:30 UTC \(30 min\)/)
  const id = ongoing.match(/<id>(tag:status\.test,2026:outage\/\d+)<\/id>/)[1]

  state.home = 200
  for (const minute of ['10:03', '10:04']) await run(db, fetcher, minute)
  const resolved = renderFeed(await loadStatus(db, at('10:05'), settings), 'https://status.test')

  assert.match(resolved, /<title>Home page: outage resolved<\/title>/)
  assert.ok(resolved.includes(`<id>${id}</id>`))
  assert.doesNotMatch(resolved, /Home page: unavailable/)
})

test('maintenance summaries and configured names are escaped', async () => {
  const db = d1()
  plan(db, '2026-12-01T00:00', '2026-12-08T10:00', '2026-12-08T10:30', '<b>Upgrade</b>')
  const hostile = parseSettings({
    APP_NAME: '<script>alert(1)</script>',
    BASE_URL: 'https://app.test',
    PROBES: [{ name: '<img src=x onerror=alert(1)>', path: '/', about: '"><svg onload=alert(1)>' }]
  })

  const html = renderStatus(await loadStatus(db, at('10:00'), hostile))

  assert.doesNotMatch(html, /<b>|<script>|<img|<svg onload/)
})

test('the page is served with a strict policy, from the cache for a minute', async () => {
  const { default: worker } = await import('../src/index.ts')
  const store = new Map()
  globalThis.caches = {
    default: {
      match: async request => store.get(request.url)?.clone(),
      put: async (request, response) => void store.set(request.url, response)
    }
  }
  const db = d1()
  let reads = 0
  const counted = { prepare: sql => (reads++, db.prepare(sql)) }
  const env = { DB: counted, APP_NAME: 'Acme', BASE_URL: 'https://app.test', PROBES }
  const pending = []
  const ctx = { waitUntil: promise => pending.push(promise) }
  const get = (path = '/', method = 'GET') => worker.fetch(new Request(`https://status.example.com${path}`, { method }), env, ctx)

  const first = await get()
  await Promise.all(pending)
  const readsForOnePage = reads
  const second = await get()

  assert.equal(first.status, 200)
  assert.match(first.headers.get('Content-Security-Policy'), /default-src 'none'/)
  assert.equal(first.headers.get('Cache-Control'), 'no-cache')
  assert.match(await second.text(), /<title>Acme status<\/title>/)
  assert.equal(reads, readsForOnePage, 'the second view reads nothing from D1')
  assert.doesNotMatch(await (await get()).text(), /<script|<link rel="stylesheet"|<img/)

  const feed = await get('/feed.atom')
  assert.match(feed.headers.get('Content-Type'), /^application\/atom\+xml/)
  assert.match(await feed.text(), /<title>Acme status<\/title>/)
  assert.equal((await get('/other')).status, 404)
  assert.equal((await get('/', 'POST')).status, 405)
})

test('settings default to the pages every Moneygun app has and reject mistakes', () => {
  const defaults = parseSettings({ BASE_URL: 'https://app.example.com/' })
  assert.deepEqual(
    defaults.surfaces.map(s => [s.key, s.path]),
    [
      ['home-page', '/'],
      ['sign-in-page', '/session/new']
    ]
  )
  assert.equal(defaults.baseUrl, 'https://app.example.com')
  assert.deepEqual([defaults.noticeHours, defaults.targetPercent, defaults.appName], [48, 99.5, 'This app'])
  assert.equal(DEFAULT_PROBES[1].contains, 'action="/session"')

  const json = parseSettings({ BASE_URL: 'https://app.example.com', PROBES: '[{"name":"Docs","path":"/docs"}]' })
  assert.equal(json.surfaces[0].key, 'docs')

  const bad = overrides => () => parseSettings({ BASE_URL: 'https://app.example.com', ...overrides })
  assert.throws(() => parseSettings({ BASE_URL: 'app.example.com' }), /BASE_URL/)
  assert.throws(bad({ PROBES: [{ name: 'Health', path: '/' }] }), /reserved/)
  assert.throws(
    bad({
      PROBES: [
        { name: 'A b', path: '/' },
        { name: 'a-b', path: '/x' }
      ]
    }),
    /different/
  )
  assert.throws(bad({ PROBES: [{ name: 'Home', path: 'home' }] }), /start with \//)
  assert.throws(bad({ PROBES: [] }), /between 1 and/)
  assert.throws(bad({ PROBES: Array.from({ length: MAX_PROBES + 1 }, (_, i) => ({ name: `Page ${i}`, path: '/' })) }), /between 1 and/)
  assert.throws(bad({ PROBES: 'not json' }), /valid JSON/)
  assert.throws(bad({ MAINTENANCE_NOTICE_HOURS: 1.5 }), /whole number/)
  assert.throws(bad({ TARGET_PERCENT: 0 }), /TARGET_PERCENT/)
})

test('the shipped wrangler.jsonc is valid, and the deploy refuses it until its example values are replaced', () => {
  const file = new URL('../wrangler.jsonc', import.meta.url)
  const config = parseJsonc(readFileSync(file, 'utf8'))
  assert.ok(readConfig().settings.surfaces.length >= 1)
  assert.equal(placeholders(config).length, 3, 'domain, BASE_URL and database_id')

  const filled = structuredClone(config)
  filled.routes[0].pattern = 'status.acme.dev'
  filled.vars.BASE_URL = 'https://app.acme.dev'
  filled.d1_databases[0].database_id = '3f6c1a52-9d0e-4b8a-8c4e-7a1b2c3d4e5f'
  assert.deepEqual(placeholders(filled), [])
  assert.deepEqual(parseJsonc('{ "url": "https://x.test", /* note */ "n": [1,], // end\n}'), { url: 'https://x.test', n: [1] })
})

test('a probe keeps its history under a stable key when it is renamed', () => {
  const [page] = parseSettings({ BASE_URL: 'https://app.test', PROBES: [{ name: 'Marketing site', key: 'home-page', path: '/' }] }).surfaces
  assert.deepEqual([page.key, page.name], ['home-page', 'Marketing site'])
  assert.throws(() => parseSettings({ BASE_URL: 'https://app.test', PROBES: [{ name: 'A', key: 'Not A Key', path: '/' }] }), /key/)
})

test('values reach the database as quoted SQL literals, so a summary cannot inject', () => {
  assert.equal(
    bind('INSERT INTO maintenance (summary, n) VALUES (?, ?)', ["Bob's '); DROP TABLE maintenance; --", 3]),
    "INSERT INTO maintenance (summary, n) VALUES ('Bob''s ''); DROP TABLE maintenance; --', 3)"
  )
  assert.throws(() => bind('SELECT ?', ['a\u0000b']), /Control characters/)
  assert.throws(() => bind('SELECT ?, ?', [1]), /Fewer/)
  assert.throws(() => bind('SELECT ?', [1, 2]), /More/)

  const sqlite = new DatabaseSync(':memory:')
  sqlite.exec(schema)
  sqlite.exec(
    bind('INSERT INTO maintenance (starts_at, ends_at, summary) VALUES (?, ?, ?)', [
      '2026-12-20T03:00',
      '2026-12-20T03:30',
      "It's a test; DROP TABLE availability"
    ])
  )
  assert.equal(sqlite.prepare('SELECT summary FROM maintenance').get().summary, "It's a test; DROP TABLE availability")
  assert.equal(sqlite.prepare('SELECT count(*) AS n FROM availability').get().n, 0)
})
