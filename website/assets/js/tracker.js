// First-party, cookie-free website analytics. Hugo publishes this file at
// /p/s.js when params.analytics.enabled is true; the collector that receives
// what it sends is scripts/analytics/collect.ts, served at /p/e.
//
// What it sends: the page address (path and campaign tags only), the referring
// site's origin, and a few events. What it never does: set a cookie, write a
// visitor identifier to the browser, or fingerprint. The one thing it stores is
// the visitor's own opt-out choice, under OPT_OUT_KEY. docs/analytics.md has
// the full list.
//
// Public API:
//   window.track('Signup', { plan: 'pro' })   a named event with properties
//   <a data-track="Signup" data-track-plan="pro">   the same, from markup
//   <button data-analytics-optout>              wired up by this script
;(function () {
  var OPT_OUT_KEY = 'analytics-opt-out'
  var DEFAULT_ENDPOINT = '/p/e'
  var CAMPAIGN_TAGS = ['utm_source', 'utm_medium', 'utm_campaign']
  var DOWNLOAD = /\.(7z|csv|dmg|docx?|epub|exe|gz|iso|key|msi|pdf|pkg|pptx?|rar|tar|txt|xlsx?|zip)$/i

  var script = document.currentScript
  var endpoint = (script && script.getAttribute('data-endpoint')) || DEFAULT_ENDPOINT
  var isNotFound = !!(script && script.hasAttribute('data-404'))

  // The same decision is made before every send, so turning the opt-out on
  // takes effect without a reload.
  function optedOut() {
    try {
      return localStorage.getItem(OPT_OUT_KEY) === '1'
    } catch (e) {
      return false
    }
  }

  // Browsers that ask not to be tracked (Do Not Track, Global Privacy Control).
  function signalsNoTracking() {
    return (
      navigator.doNotTrack === '1' ||
      window.doNotTrack === '1' ||
      navigator.msDoNotTrack === '1' ||
      navigator.globalPrivacyControl === true
    )
  }

  // Local development, file previews and automated browsers are not visitors.
  function notAVisitor() {
    var host = location.hostname
    return (
      location.protocol === 'file:' ||
      host === 'localhost' ||
      host === '127.0.0.1' ||
      host === '[::1]' ||
      navigator.webdriver === true
    )
  }

  function active() {
    return !signalsNoTracking() && !optedOut() && !notAVisitor()
  }

  // Only the path and campaign tags leave the browser. The collector discards
  // the rest of the query string anyway; not sending it is the stronger promise.
  function pageUrl(href) {
    var url = new URL(href)
    var kept = new URL(url.origin + url.pathname)
    CAMPAIGN_TAGS.forEach(function (key) {
      var value = url.searchParams.get(key)
      if (value) kept.searchParams.set(key, value)
    })
    return kept.href
  }

  function referrerOrigin(value) {
    if (!value) return undefined
    try {
      return new URL(value).origin
    } catch (e) {
      return undefined
    }
  }

  function send(payload) {
    var body = JSON.stringify(payload)
    try {
      if (navigator.sendBeacon && navigator.sendBeacon(endpoint, body)) return
    } catch (e) {}
    try {
      fetch(endpoint, { method: 'POST', body: body, keepalive: true, credentials: 'omit', headers: { 'content-type': 'text/plain' } }).catch(function () {})
    } catch (e) {}
  }

  function report(name, props) {
    if (!active() || !name) return
    var payload = { n: String(name), u: pageUrl(location.href), r: referrerOrigin(document.referrer) }
    if (props && typeof props === 'object') payload.p = props
    send(payload)
  }

  window.track = report

  // data-track-plan="pro" becomes { plan: 'pro' }
  function propsFromDataset(dataset) {
    var props = {}
    var found = false
    Object.keys(dataset).forEach(function (key) {
      if (key.length > 5 && key.indexOf('track') === 0) {
        props[key.charAt(5).toLowerCase() + key.slice(6)] = dataset[key]
        found = true
      }
    })
    return found ? props : undefined
  }

  function linkIn(event) {
    var target = event.target
    return target && target.closest ? target.closest('a[href]') : null
  }

  function onLinkClick(event) {
    var link = linkIn(event)
    if (!link) return

    var marked = link.closest('[data-track]')
    if (marked && marked.dataset.track) report(marked.dataset.track, propsFromDataset(marked.dataset))

    if (!/^https?:$/.test(link.protocol)) return
    if (link.host !== location.host) report('Outbound Link: Click', { url: link.href })
    else if (link.hasAttribute('download') || DOWNLOAD.test(link.pathname)) report('File Download', { url: link.href })
  }

  document.addEventListener('click', onLinkClick)
  document.addEventListener('auxclick', function (event) {
    if (event.button === 1) onLinkClick(event)
  })

  // Buttons and other elements carrying data-track; links are handled above.
  document.addEventListener('click', function (event) {
    var target = event.target
    var marked = target && target.closest ? target.closest('[data-track]') : null
    if (!marked || !marked.dataset.track || marked.tagName === 'FORM' || linkIn(event)) return
    report(marked.dataset.track, propsFromDataset(marked.dataset))
  })

  document.addEventListener('submit', function (event) {
    var form = event.target
    if (!form || !form.tagName) return
    var props = propsFromDataset(form.dataset || {}) || {}
    var id = form.id || (form.getAttribute && form.getAttribute('name'))
    if (id) props.form = id
    report('Form: Submission', props)
    if (form.dataset && form.dataset.track) report(form.dataset.track, propsFromDataset(form.dataset))
  })

  // Reading time and scroll depth. The browser tells us when a page is hidden
  // or left; each report carries the time visible since the previous one and the
  // deepest scroll so far. Bots that load a page and stop never send one, which
  // is what the collector's "human views" rely on.
  var visibleSince = document.visibilityState === 'visible' ? Date.now() : null
  var deepest = 0

  function scrollPercent() {
    var root = document.documentElement
    var total = Math.max(root.scrollHeight || 0, root.offsetHeight || 0)
    if (!total) return 0
    var seen = (window.scrollY || window.pageYOffset || 0) + (window.innerHeight || root.clientHeight || 0)
    return Math.max(0, Math.min(100, Math.round((seen / total) * 100)))
  }

  function measureScroll() {
    deepest = Math.max(deepest, scrollPercent())
  }

  function flush() {
    measureScroll()
    var elapsed = visibleSince === null ? 0 : Date.now() - visibleSince
    visibleSince = null
    if (elapsed <= 0) return
    if (!active()) return
    send({ n: 'engagement', u: pageUrl(location.href), sd: deepest, e: Math.max(0, elapsed) })
  }

  window.addEventListener('scroll', measureScroll, { passive: true })
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'hidden') flush()
    else if (visibleSince === null) visibleSince = Date.now()
  })
  window.addEventListener('pagehide', flush)

  // The opt-out control (the analytics-optout shortcode). Without this script
  // the control stays hidden, because there is nothing to switch off.
  function wireOptOut() {
    document.querySelectorAll('[data-analytics-optout]').forEach(function (root) {
      var button = root.querySelector('button')
      if (!button) return
      function render() {
        var signal = signalsNoTracking()
        var off = optedOut()
        root.querySelector('[data-state="on"]').hidden = signal || off
        root.querySelector('[data-state="off"]').hidden = !off || signal
        root.querySelector('[data-state="signal"]').hidden = !signal
        button.hidden = signal
        button.textContent = off ? button.getAttribute('data-label-off') : button.getAttribute('data-label-on')
      }
      button.addEventListener('click', function () {
        try {
          if (optedOut()) localStorage.removeItem(OPT_OUT_KEY)
          else localStorage.setItem(OPT_OUT_KEY, '1')
        } catch (e) {}
        render()
      })
      root.hidden = false
      render()
    })
  }
  wireOptOut()

  report(isNotFound ? '404' : 'pageview')
})()
