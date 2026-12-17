import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import { record } from '../../scripts/analytics/collect.ts'
import { d1, hitRequest } from './support/d1.mjs'

const source = readFileSync(new URL('../assets/js/tracker.js', import.meta.url), 'utf8')

// A browser reduced to what tracker.js touches. `sent` collects the beacons.
function browser({
  href = 'https://example.com/pricing/?utm_source=newsletter&utm_medium=email&email=someone@example.net#plans',
  referrer = 'https://www.google.com/search?q=private',
  visible = true,
  storage = {},
  navigator: extra = {},
  scriptAttributes = {},
  scrollY = 0,
  optOutControls = []
} = {}) {
  const listeners = {}
  const sent = []
  let clock = 1_000_000
  const page = new URL(href)
  const document = {
    currentScript: {
      getAttribute: name => scriptAttributes[name] ?? null,
      hasAttribute: name => name in scriptAttributes
    },
    referrer,
    visibilityState: visible ? 'visible' : 'hidden',
    documentElement: { scrollHeight: 4000, offsetHeight: 4000, clientHeight: 1000 },
    addEventListener: (name, handler) => ((listeners[`document:${name}`] ??= []).push(handler), undefined),
    querySelectorAll: selector => (selector === '[data-analytics-optout]' ? optOutControls : [])
  }
  const window = {
    scrollY,
    innerHeight: 1000,
    addEventListener: (name, handler) => ((listeners[`window:${name}`] ??= []).push(handler), undefined)
  }
  const navigator = {
    sendBeacon: (url, body) => (sent.push({ url, ...JSON.parse(body) }), true),
    ...extra
  }
  const localStorage = {
    getItem: key => storage[key] ?? null,
    setItem: (key, value) => (storage[key] = String(value)),
    removeItem: key => delete storage[key]
  }
  const Date = { now: () => clock }
  const location = {
    get href() {
      return page.href
    },
    hostname: page.hostname,
    host: page.host,
    protocol: page.protocol
  }
  runInNewContext(source, {
    document,
    window,
    navigator,
    localStorage,
    location,
    URL,
    Date,
    JSON,
    Object,
    Math,
    String,
    fetch: () => Promise.reject(new Error('no fetch'))
  })

  return {
    sent,
    window,
    document,
    storage,
    advance: ms => (clock += ms),
    fire: (target, name, event = {}) => (listeners[`${target}:${name}`] || []).forEach(handler => handler(event)),
    hide() {
      document.visibilityState = 'hidden'
      ;(listeners['document:visibilitychange'] || []).forEach(handler => handler({}))
    },
    show() {
      document.visibilityState = 'visible'
      ;(listeners['document:visibilitychange'] || []).forEach(handler => handler({}))
    }
  }
}

function link(href, { dataset = {}, attributes = {}, base = 'https://example.com/' } = {}) {
  const url = new URL(href, base)
  const element = {
    href: url.href,
    host: url.host,
    protocol: url.protocol,
    pathname: url.pathname,
    dataset,
    hasAttribute: name => name in attributes,
    closest: selector => (selector === 'a[href]' ? element : selector === '[data-track]' && dataset.track ? element : null)
  }
  return element
}

test('a page view carries the path and campaign tags, the referring origin, and nothing else', () => {
  const { sent } = browser()
  assert.deepEqual(sent, [
    { url: '/p/e', n: 'pageview', u: 'https://example.com/pricing/?utm_source=newsletter&utm_medium=email', r: 'https://www.google.com' }
  ])
})

test('the collector endpoint can be configured, and a 404 page reports a 404 instead of a page view', () => {
  const { sent } = browser({ scriptAttributes: { 'data-endpoint': '/stats/in', 'data-404': '' } })
  assert.equal(sent.length, 1)
  assert.equal(sent[0].url, '/stats/in')
  assert.equal(sent[0].n, '404')
})

test('Do Not Track, Global Privacy Control and the stored opt-out each stop everything', () => {
  for (const options of [
    { navigator: { doNotTrack: '1' } },
    { navigator: { globalPrivacyControl: true } },
    { storage: { 'analytics-opt-out': '1' } },
    { navigator: { webdriver: true } },
    { href: 'http://localhost:4000/' }
  ]) {
    const page = browser(options)
    page.window.track('Signup')
    page.hide()
    assert.deepEqual(page.sent, [], JSON.stringify(options))
  }
})

test('switching the opt-out on takes effect without a reload', () => {
  const page = browser()
  page.window.track('First')
  page.storage['analytics-opt-out'] = '1'
  page.window.track('Second')
  assert.deepEqual(
    page.sent.map(s => s.n),
    ['pageview', 'First']
  )
})

test('window.track sends a named event with properties', () => {
  const page = browser()
  page.window.track('Signup', { plan: 'pro' })
  assert.deepEqual(page.sent.at(-1), { url: '/p/e', n: 'Signup', u: page.sent[0].u, r: 'https://www.google.com', p: { plan: 'pro' } })
})

test('outbound links, downloads and form submissions are reported, ordinary links are not', () => {
  const page = browser()
  const click = element => page.fire('document', 'click', { target: { closest: selector => (selector === 'a[href]' ? element : null) } })
  const names = () => page.sent.slice(1).map(s => s.n)

  click(link('https://elsewhere.example/path?x=1'))
  click(link('/guide.pdf'))
  click(link('/docs/', { attributes: {} }))
  click(link('/export', { attributes: { download: '' } }))
  click(link('mailto:team@example.com'))
  assert.deepEqual(names(), ['Outbound Link: Click', 'File Download', 'File Download'])
  assert.equal(page.sent[1].p.url, 'https://elsewhere.example/path?x=1')

  page.fire('document', 'submit', { target: { tagName: 'FORM', id: 'newsletter', dataset: {}, getAttribute: () => null } })
  assert.deepEqual(page.sent.at(-1).p, { form: 'newsletter' })
  assert.equal(page.sent.at(-1).n, 'Form: Submission')
})

test('data-track attributes become events with properties, on links and on other elements', () => {
  const page = browser()
  const button = { tagName: 'BUTTON', dataset: { track: 'Pricing viewed', trackPlan: 'pro', other: 'ignored' } }
  button.closest = selector => (selector === '[data-track]' ? button : null)
  page.fire('document', 'click', { target: button })
  assert.deepEqual(page.sent.at(-1).p, { plan: 'pro' })
  assert.equal(page.sent.at(-1).n, 'Pricing viewed')

  const before = page.sent.length
  page.fire('document', 'click', {
    target: { closest: selector => (selector === 'a[href]' ? link('/signup/', { dataset: { track: 'Signup start' } }) : null) }
  })
  assert.deepEqual(
    page.sent.slice(before).map(s => s.n),
    ['Signup start']
  )
})

test('leaving the page reports time visible since the last report and the deepest scroll', () => {
  const page = browser()
  page.advance(4000)
  page.window.scrollY = 1500
  page.fire('window', 'scroll')
  page.window.scrollY = 200
  page.fire('window', 'scroll')
  page.hide()

  assert.deepEqual(page.sent.at(-1), { url: '/p/e', n: 'engagement', u: page.sent[0].u, sd: 63, e: 4000 })

  // pagehide right after the page was hidden has nothing new to say
  const count = page.sent.length
  page.fire('window', 'pagehide')
  assert.equal(page.sent.length, count)

  // coming back starts a new reading period; scroll depth stays the maximum
  page.show()
  page.advance(2500)
  page.fire('window', 'pagehide')
  assert.deepEqual(page.sent.at(-1), { url: '/p/e', n: 'engagement', u: page.sent[0].u, sd: 63, e: 2500 })
})

test('a page that was never visible reports no reading time', () => {
  const page = browser({ visible: false })
  page.advance(60_000)
  page.fire('window', 'pagehide')
  assert.deepEqual(
    page.sent.map(s => s.n),
    ['pageview']
  )
})

test('what the script sends is what the collector turns into a human visitor', async () => {
  const db = d1()
  const page = browser()
  page.advance(5000)
  page.window.track('Signup', { plan: 'pro' })
  page.hide()

  for (const payload of page.sent) {
    const request = hitRequest(payload, { ip: '203.0.113.9' })
    await record(db, request, await request.text(), new Date('2026-12-01T10:00:00Z'))
  }

  const rows = db.sqlite.prepare('SELECT name, path, referrer, utm_source, props FROM human_hits ORDER BY id').all()
  assert.deepEqual(
    rows.map(r => ({ ...r })),
    [
      { name: 'pageview', path: '/pricing/', referrer: 'google.com', utm_source: 'newsletter', props: null },
      { name: 'Signup', path: '/pricing/', referrer: 'google.com', utm_source: 'newsletter', props: '{"plan":"pro"}' }
    ]
  )
  assert.deepEqual({ ...db.sqlite.prepare('SELECT scroll_depth, engaged_ms FROM human_engagements').get() }, { scroll_depth: 25, engaged_ms: 5000 })

  // a visitor that only loads the page and leaves is not counted as a person
  const other = browser()
  for (const payload of other.sent) {
    const request = hitRequest(payload, { ip: '203.0.113.10' })
    await record(db, request, await request.text(), new Date('2026-12-01T10:00:00Z'))
  }
  assert.equal(db.sqlite.prepare('SELECT count(DISTINCT visitor) AS n FROM hits').get().n, 2)
  assert.equal(db.sqlite.prepare('SELECT count(DISTINCT visitor) AS n FROM human_hits').get().n, 1)
})

test('the tracker never writes a cookie or an identifier, and its only stored value is the opt-out key', () => {
  const code = source.replace(/^\s*\/\/.*$/gm, '')
  assert.ok(!/document\.cookie/.test(code), 'no cookies')
  assert.ok(!/sessionStorage|indexedDB|Math\.random|crypto/.test(code), 'no identifiers')
  const keys = [...code.matchAll(/(?:setItem|getItem|removeItem)\(([A-Z_]+)/g)].map(m => m[1])
  assert.deepEqual([...new Set(keys)], ['OPT_OUT_KEY'])

  const hidden = browser()
  hidden.window.track('x')
  assert.deepEqual(hidden.storage, {}, 'a normal visit stores nothing in the browser')
})

function optOutControl() {
  const states = {
    on: { hidden: false },
    off: { hidden: true },
    signal: { hidden: true }
  }
  const handlers = []
  const attributes = { 'data-label-on': 'Exclude my visits', 'data-label-off': 'Count my visits again' }
  const button = {
    hidden: false,
    textContent: '',
    getAttribute: name => attributes[name],
    addEventListener: (name, handler) => handlers.push(handler)
  }
  const root = {
    hidden: true,
    querySelector: selector => (selector === 'button' ? button : states[/data-state="(\w+)"/.exec(selector)[1]]),
    states,
    button,
    click: () => handlers.forEach(handler => handler({}))
  }
  return root
}

test('the opt-out control shows the state, toggles the stored choice and hides when the browser already asks not to be tracked', () => {
  const control = optOutControl()
  const page = browser({ optOutControls: [control] })
  assert.equal(control.hidden, false)
  assert.equal(control.states.on.hidden, false)
  assert.equal(control.button.textContent, 'Exclude my visits')

  control.click()
  assert.deepEqual(page.storage, { 'analytics-opt-out': '1' })
  assert.equal(control.states.off.hidden, false)
  assert.equal(control.states.on.hidden, true)
  assert.equal(control.button.textContent, 'Count my visits again')

  control.click()
  assert.deepEqual(page.storage, {})

  const signalled = optOutControl()
  browser({ optOutControls: [signalled], navigator: { globalPrivacyControl: true } })
  assert.equal(signalled.states.signal.hidden, false)
  assert.equal(signalled.button.hidden, true)
})
