import test from 'node:test'
import assert from 'node:assert/strict'
import { collect, record } from '../../scripts/analytics/collect.ts'
import { AGENT, d1, hitRequest } from './support/d1.mjs'

const pageview = {
  n: 'pageview',
  u: 'https://example.com/pricing/?utm_source=newsletter&utm_medium=email&email=someone@example.net',
  r: 'https://www.google.com/search?q=private+search'
}

async function store(db, payload, options, now = new Date('2026-12-01T10:00:00Z')) {
  const request = hitRequest(payload, options)
  await record(db, request, await request.text(), now)
}

test('a pageview becomes one row with campaign tags and no visitor identifiers', async () => {
  const db = d1()
  await store(db, pageview)

  const rows = db.sqlite.prepare('SELECT * FROM hits').all()
  assert.equal(rows.length, 1)
  const [row] = rows
  assert.equal(row.path, '/pricing/')
  assert.equal(row.referrer, 'google.com')
  assert.equal(row.utm_source, 'newsletter')
  assert.equal(row.utm_medium, 'email')
  assert.equal(row.country, 'DE')
  assert.equal(row.region, 'Bavaria')
  assert.equal(row.city, 'Munich')
  assert.equal(row.os, 'macOS')
  assert.equal(row.device, 'desktop')
  assert.equal(row.browser, 'Safari')
  assert.match(row.visitor, /^[0-9a-f]{16}$/)

  const stored = JSON.stringify(row)
  for (const secret of ['203.0.113.7', 'someone@example.net', 'private+search', 'Macintosh', 'session=abc']) {
    assert.ok(!stored.includes(secret), `row must not contain ${secret}`)
  }
})

test('the database holds no raw IP address or user-agent string anywhere, salts included', async () => {
  const db = d1()
  await store(db, pageview)
  await store(db, { n: 'engagement', u: pageview.u, sd: 50, e: 2000 })
  await store(db, { n: 'Signup', u: pageview.u, p: { plan: 'pro' } })

  for (const table of ['hits', 'engagements', 'salts']) {
    const stored = JSON.stringify(db.sqlite.prepare(`SELECT * FROM ${table}`).all())
    assert.ok(!stored.includes('203.0.113.7'), `${table} must not contain the IP address`)
    assert.ok(!stored.includes('Mozilla'), `${table} must not contain the user agent`)
  }
})

test('engagement reports add up to time on page and deepest scroll, apart from page views', async () => {
  const db = d1()
  await store(db, pageview)
  await store(db, { n: 'engagement', u: pageview.u, sd: 40, e: 3000 })
  await store(db, { n: 'engagement', u: pageview.u, sd: 85, e: 12000 })
  await store(db, { n: 'engagement', u: pageview.u, sd: 900, e: 99 * 60 * 60 * 1000 })
  await store(db, { n: 'engagement', u: pageview.u, sd: 'deep', e: -5 })
  await store(db, { n: 'engagement', u: 'https://attacker.example/', sd: 50, e: 1000 })

  assert.equal(db.sqlite.prepare('SELECT count(*) AS n FROM hits').get().n, 1)
  const page = db.sqlite
    .prepare(
      `SELECT e.path, sum(e.engaged_ms) AS ms, max(e.scroll_depth) AS scroll, count(*) AS reports
       FROM engagements e JOIN hits h ON h.visitor = e.visitor AND h.path = e.path GROUP BY e.path`
    )
    .get()
  assert.deepEqual({ ...page }, { path: '/pricing/', ms: 3000 + 12000 + 30 * 60 * 1000, scroll: 85, reports: 3 })
})

test('a hit deletes statistics older than two years', async () => {
  const db = d1()
  await store(db, pageview, { ip: '198.51.100.1' }, new Date('2024-11-30T23:00:00Z'))
  await store(db, { n: 'engagement', u: pageview.u, sd: 50, e: 1000 }, { ip: '198.51.100.1' }, new Date('2024-11-30T23:00:00Z'))
  await store(db, pageview, { ip: '198.51.100.2' }, new Date('2024-12-01T08:00:00Z'))
  await store(db, pageview, {}, new Date('2026-12-01T10:00:00Z'))

  assert.deepEqual(
    db.sqlite
      .prepare('SELECT at FROM hits ORDER BY at')
      .all()
      .map(r => r.at),
    ['2024-12-01T08:00:00Z', '2026-12-01T10:00:00Z']
  )
  assert.equal(db.sqlite.prepare('SELECT count(*) AS n FROM engagements').get().n, 0)
})

test('the human views leave out bot user agents and data-centre networks, with their engagement', async () => {
  const db = d1()
  await store(db, pageview)
  await store(db, { n: 'engagement', u: pageview.u, sd: 60, e: 8000 })
  await store(db, pageview, { ip: '198.51.100.3', asn: 16509 })
  await store(db, { n: 'engagement', u: pageview.u, sd: 100, e: 1 }, { ip: '198.51.100.3', asn: 16509 })
  await store(db, pageview, { ip: '198.51.100.4', agent: 'python-requests/2.32' })

  assert.equal(db.sqlite.prepare('SELECT count(*) AS n FROM hits').get().n, 3)
  assert.deepEqual(
    db.sqlite
      .prepare('SELECT asn FROM human_hits')
      .all()
      .map(r => r.asn),
    [3320]
  )
  assert.deepEqual(
    db.sqlite
      .prepare('SELECT scroll_depth FROM human_engagements')
      .all()
      .map(r => r.scroll_depth),
    [60]
  )
})

test('a visitor counts as a person only after reading time or an event, and never from a proxy carrier', async () => {
  const db = d1()
  const report = { n: 'engagement', u: pageview.u, sd: 60, e: 8000 }
  const visit = async (ip, asn, ...payloads) => {
    for (const payload of payloads) await store(db, payload, { ip, asn })
  }

  await visit('198.51.100.1', 1001, pageview)
  await visit('198.51.100.2', 1002, pageview, { ...pageview, n: '404' })
  await visit('198.51.100.3', 1003, pageview, report)
  await visit('198.51.100.4', 1004, pageview, { ...pageview, n: 'Signup' })
  await visit('198.51.100.5', 2914, pageview, report)

  assert.deepEqual(
    db.sqlite
      .prepare('SELECT DISTINCT asn FROM human_hits ORDER BY asn')
      .all()
      .map(r => r.asn),
    [1003, 1004]
  )
})

test('the seeded network list covers the cloud providers and carriers the views rely on', () => {
  const asns = new Set(
    d1()
      .sqlite.prepare('SELECT asn FROM datacenter_networks')
      .all()
      .map(r => r.asn)
  )
  for (const asn of [16509, 15169, 8075, 24940, 14061, 2914, 3257, 3491]) assert.ok(asns.has(asn), `AS${asn} is listed`)
  assert.ok(!asns.has(13335), "Cloudflare's own network stays out: WARP users are people")
})

test('event properties are kept and heartbeats, foreign pages and junk are not stored', async () => {
  const db = d1()
  await store(db, { n: 'Get quote', u: 'https://example.com/pricing/', p: { placement: 'pricing' } })
  await store(db, { n: 'engagement', u: 'https://example.com/pricing/', sd: 80, e: 4000 })
  await store(db, { n: 'pageview', u: 'https://attacker.example/' })
  await store(db, 'not json')

  const rows = db.sqlite.prepare('SELECT name, props FROM hits').all()
  assert.deepEqual(
    rows.map(r => ({ ...r })),
    [{ name: 'Get quote', props: '{"placement":"pricing"}' }]
  )
})

test('outbound link properties keep the address but not its query string, and stay valid JSON', async () => {
  const db = d1()
  await store(db, {
    n: 'Outbound Link: Click',
    u: 'https://example.com/',
    p: { url: 'https://app.example.com/session/new?token=secret#x', note: 'x'.repeat(5000) }
  })

  const { url, note } = JSON.parse(db.sqlite.prepare('SELECT props FROM hits').get().props)
  assert.equal(url, 'https://app.example.com/session/new')
  assert.equal(note.length, 300)
})

test('a visitor hash links hits within a day but not across days', async () => {
  const db = d1()
  await store(db, pageview, {}, new Date('2026-12-01T09:00:00Z'))
  await store(db, pageview, {}, new Date('2026-12-01T18:00:00Z'))
  await store(db, pageview, { ip: '198.51.100.9' }, new Date('2026-12-01T18:00:00Z'))
  await store(db, pageview, {}, new Date('2026-12-02T09:00:00Z'))

  const [first, sameDay, otherPerson, nextDay] = db.sqlite
    .prepare('SELECT visitor FROM hits ORDER BY id')
    .all()
    .map(r => r.visitor)
  assert.equal(first, sameDay)
  assert.notEqual(first, otherPerson)
  assert.notEqual(first, nextDay)
  assert.deepEqual(
    db.sqlite
      .prepare('SELECT day FROM salts')
      .all()
      .map(r => r.day),
    ['2026-12-02']
  )
})

test('a request without an IP address is stored without a visitor code', async () => {
  const db = d1()
  const request = hitRequest(pageview)
  request.headers.delete('cf-connecting-ip')
  await record(db, request, await request.text(), new Date('2026-12-01T10:00:00Z'))

  assert.equal(db.sqlite.prepare('SELECT visitor FROM hits').get().visitor, null)
})

test('the handler answers the same way whether the database works, fails or is not bound', async t => {
  const broken = {
    prepare: () => {
      throw new Error('D1 is down')
    },
    batch: async () => {
      throw new Error('D1 is down')
    }
  }
  const working = d1()
  t.mock.method(console, 'error', () => {})

  for (const env of [{}, { ANALYTICS: broken }, { ANALYTICS: working }]) {
    const pending = []
    const response = await collect({ request: hitRequest(pageview), env, waitUntil: p => pending.push(p) })
    await Promise.all(pending)
    assert.equal(response.status, 202)
    assert.equal(await response.text(), '')
  }

  assert.equal(working.sqlite.prepare('SELECT count(*) AS n FROM hits').get().n, 1)
  assert.equal(console.error.mock.callCount(), 1)
})

test('the handler stores nothing for other methods, oversized bodies or visitors who ask not to be tracked', async () => {
  const db = d1()
  const send = async (request, expected) => {
    const pending = []
    const response = await collect({ request, env: { ANALYTICS: db }, waitUntil: p => pending.push(p) })
    await Promise.all(pending)
    assert.equal(response.status, expected)
  }

  await send(hitRequest(null, { method: 'GET' }), 405)
  await send(hitRequest({ ...pageview, p: { note: 'x'.repeat(20000) } }), 413)
  await send(hitRequest(pageview, { headers: { dnt: '1' } }), 204)
  await send(hitRequest(pageview, { headers: { 'sec-gpc': '1' } }), 204)

  assert.equal(db.sqlite.prepare('SELECT count(*) AS n FROM hits').get().n, 0)
  await send(hitRequest(pageview, { headers: { dnt: '0' }, agent: AGENT }), 202)
  assert.equal(db.sqlite.prepare('SELECT count(*) AS n FROM hits').get().n, 1)
})
