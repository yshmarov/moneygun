import test from 'node:test'
import assert from 'node:assert/strict'
import { load, story, visits } from '../../scripts/analytics/visits.mjs'
import { d1 } from './support/d1.mjs'

const hit = (visitor, at, path, more = {}) => ({
  visitor,
  at: `2026-12-01T${at}:00Z`,
  path,
  name: 'pageview',
  country: 'US',
  region: 'Idaho',
  city: 'Boise',
  network: 'Cable One',
  device: 'desktop',
  os: 'macOS',
  browser: 'Chrome',
  referrer: null,
  utm_source: null,
  props: null,
  ...more
})
const read = (visitor, at, path, engaged_ms, scroll_depth) => ({ visitor, at: `2026-12-01T${at}:00Z`, path, engaged_ms, scroll_depth })

const hits = [
  hit('a', '09:00', '/', { referrer: 'google.com' }),
  hit('a', '09:05', '/pricing/'),
  hit('a', '09:06', '/pricing/', { name: 'Signup start', props: '{"placement":"pricing"}' }),
  hit('b', '09:10', '/', { country: 'FR', city: 'Lyon', region: null }),
  hit('a', '09:50', '/')
]
const engagements = [
  read('a', '09:05', '/', 4000, 40),
  read('a', '09:07', '/pricing/', 50000, 60),
  read('a', '09:20', '/pricing/', 40000, 90),
  read('b', '09:11', '/', 9000, 20)
]

test('a new visit starts after 30 quiet minutes, and keeps its own reading time', () => {
  const all = visits(hits, engagements)
  assert.deepEqual(
    all.map(v => [v.visitor, v.hits.length, v.engagements.length]),
    [
      ['a', 1, 0],
      ['b', 1, 1],
      ['a', 3, 3]
    ]
  )
  assert.equal(
    story(all[2]),
    '2026-12-01 09:00  Boise, Idaho, US  Cable One  desktop, macOS, Chrome  from google.com\n    /  4 s, 40% scrolled\n    /pricing/  2 min, 90% scrolled\n    ★ Signup start (pricing)'
  )
})

test('text from strangers cannot drive the terminal', () => {
  const [visit] = visits([hit('c', '10:00', '/\u001b[2Jx', { name: '\u001b]0;owned\u0007', props: 'not json' })], [])
  assert.doesNotMatch(story(visit), /[\u001b\u0007]/)
})

test('a site and a period read only their own rows, through the indexes', () => {
  const { sqlite } = d1()
  const queries = []
  const query = sql => (queries.push(sql), sqlite.prepare(sql).all())
  sqlite.exec(`
    INSERT INTO hits (at, site, name, path, visitor) VALUES
      ('2026-12-01T09:00:00Z', 'example.com', 'pageview', '/', 'person'), ('2026-12-01T09:00:00Z', 'example.com', 'pageview', '/', 'silent bot'),
      ('2026-12-01T09:00:00Z', 'other.example', 'pageview', '/', 'person'), ('2026-11-01T09:00:00Z', 'example.com', 'pageview', '/', 'person');
    INSERT INTO engagements (at, site, path, visitor, engaged_ms, scroll_depth) VALUES ('2026-12-01T09:01:00Z', 'example.com', '/', 'person', 5000, 50)`)

  const found = load({ query, site: 'example.com', from: '2026-12-01T00:00:00Z', to: '2026-12-02T00:00:00Z' })

  assert.deepEqual(
    found.map(v => [v.visitor, v.hits.length, v.engagements.length]),
    [['person', 1, 1]]
  )
  for (const sql of queries) {
    const plan = sqlite
      .prepare(`EXPLAIN QUERY PLAN ${sql}`)
      .all()
      .map(step => step.detail)
    assert.deepEqual(
      plan.filter(step => step.startsWith('SCAN')),
      [],
      plan.join('\n')
    )
  }
  assert.throws(() => load({ query, site: "x' OR 1=1 --", from: '', to: '' }), /host name/)
})
