import test from 'node:test'
import assert from 'node:assert/strict'
import { record } from '../../scripts/analytics/collect.ts'
import { period, report, timestamp, wranglerRows } from '../../scripts/analytics/report.mjs'
import { d1, hitRequest } from './support/d1.mjs'

async function store(db, payload, options, at) {
  const request = hitRequest(payload, options)
  await record(db, request, await request.text(), new Date(at))
}

const page = (path, extra = '') => ({ n: 'pageview', u: `https://example.com${path}${extra}`, r: 'https://news.example.org/story' })
const reading = path => ({ n: 'engagement', u: `https://example.com${path}`, sd: 80, e: 10000 })

async function seeded() {
  const db = d1()
  // ann: two visits (a gap over 30 minutes), reads, signs up, from a campaign
  await store(db, page('/', '?utm_source=newsletter&utm_medium=email&utm_campaign=launch'), { ip: '198.51.100.1' }, '2026-12-01T09:00:00Z')
  await store(db, page('/pricing/'), { ip: '198.51.100.1' }, '2026-12-01T09:20:00Z')
  await store(db, reading('/pricing/'), { ip: '198.51.100.1' }, '2026-12-01T09:21:00Z')
  await store(db, page('/pricing/'), { ip: '198.51.100.1' }, '2026-12-01T10:00:00Z')
  await store(db, { n: 'Signup', u: 'https://example.com/pricing/' }, { ip: '198.51.100.1' }, '2026-12-01T10:01:00Z')
  // bo: reads one page, from another country
  await store(db, { ...page('/'), r: undefined }, { ip: '198.51.100.2' }, '2026-12-02T12:00:00Z')
  await store(db, reading('/'), { ip: '198.51.100.2' }, '2026-12-02T12:01:00Z')
  // a crawler on a cloud network and a visitor that never reports reading time
  await store(db, page('/'), { ip: '198.51.100.3', asn: 16509 }, '2026-12-02T12:00:00Z')
  await store(db, page('/'), { ip: '198.51.100.4' }, '2026-12-02T12:00:00Z')
  // outside the period
  await store(db, page('/'), { ip: '198.51.100.5' }, '2026-11-20T12:00:00Z')
  return db
}

const run = (db, options) =>
  report({
    query: sql =>
      db.sqlite
        .prepare(sql)
        .all()
        .map(r => ({ ...r })),
    from: '2026-12-01T00:00:00Z',
    to: '2026-12-08T00:00:00Z',
    ...options
  })

test('the report counts people, visits with the 30-minute rule, pages, sources, campaigns, events and countries', async () => {
  const result = run(await seeded())

  assert.deepEqual(result.totals, { visitors: 2, visits: 3, pageviews: 4, 'pages read': 2, 'avg seconds read': 10, 'avg % scrolled': 80 })
  assert.deepEqual(
    result.pages,
    [
      { path: '/pricing/', pageviews: 2, visitors: 1 },
      { path: '/', pageviews: 2, visitors: 2 }
    ].sort((a, b) => b.pageviews - a.pageviews || (a.path < b.path ? -1 : 1))
  )
  assert.deepEqual(
    result.referrers,
    [
      { referrer: 'news.example.org', visitors: 1 },
      { referrer: 'Direct / None', visitors: 1 }
    ].sort((a, b) => b.visitors - a.visitors || (a.referrer < b.referrer ? -1 : 1))
  )
  assert.deepEqual(result.campaigns, [{ utm_source: 'newsletter', utm_medium: 'email', utm_campaign: 'launch', visitors: 1 }])
  assert.deepEqual(result.events, [{ name: 'Signup', events: 1, visitors: 1 }])
  assert.deepEqual(result.countries, [{ country: 'DE', visitors: 2 }])
})

test('--include-bots reports the raw tables, and --site narrows to one host', async () => {
  const db = await seeded()
  assert.equal(run(db, { includeBots: true }).totals.visitors, 4)
  assert.equal(run(db, { site: 'example.com' }).totals.visitors, 2)
  assert.equal(run(db, { site: 'other.example' }).totals.visitors, 0)
})

test('the period is validated before it reaches SQL', () => {
  assert.equal(timestamp('2026-12-01', 'from'), '2026-12-01T00:00:00Z')
  assert.equal(timestamp('2026-12-01T10:30:00Z', 'to'), '2026-12-01T10:30:00Z')
  for (const bad of ["2026-12-01' OR 1=1 --", '2026-13-45', 'yesterday', '2026-12-01T10:00:00+01:00']) {
    assert.throws(() => timestamp(bad, 'from'), /--from must be a date/, bad)
  }
  assert.throws(
    () => report({ query: () => [], from: '2026-12-01T00:00:00Z', to: '2026-12-02T00:00:00Z', site: "x'; DROP TABLE hits; --" }),
    /host name/
  )
  assert.throws(() => period({ from: '2026-12-08', to: '2026-12-01' }), /before/)
  assert.deepEqual(period({ to: '2026-12-08', now: new Date('2026-12-20T00:00:00Z') }), { from: '2026-12-01T00:00:00Z', to: '2026-12-08T00:00:00Z' })
  assert.deepEqual(period({ now: new Date('2026-12-08T10:00:00.123Z') }), { from: '2026-12-01T10:00:00Z', to: '2026-12-08T10:00:00Z' })
})

test('wrangler output is read with or without a banner before the JSON', () => {
  const json = JSON.stringify([{ results: [{ n: 1 }], success: true }])
  assert.deepEqual(wranglerRows(json), [{ n: 1 }])
  assert.deepEqual(wranglerRows(`Executing on remote database\n\n${json}`), [{ n: 1 }])
  assert.deepEqual(wranglerRows(`${json}\nUse --remote if you want to access the remote instance.\n`), [{ n: 1 }])
  assert.deepEqual(wranglerRows('[]'), [])
})
