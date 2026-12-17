// A classic script, loaded before the import map: a module could not report that
// the modules failed to start.
;(() => {
  const ENDPOINT = '/browser-errors'
  const MAX_PER_PAGE = 5
  // Lost connections and cancelled visits, worded by Chrome, Safari and Firefox,
  // and Turbo's nameless error for a missing frame, which its event reports below.
  const ROUTINE =
    /^(AbortError|Error: The response \(\d+\) did not contain the expected <turbo-frame|TypeError: (Failed to fetch|Load failed|NetworkError|network error|Importing a module script failed|error loading dynamically imported module))/i
  const reported = new Set()
  let sent = 0

  const isOurs = line => line.includes(`${location.origin}/assets/`) && /:\d+:\d+\)?$/.test(line.trim())

  const send = (name, frames) => {
    const page = document.querySelector('meta[name="page"]')?.content
    const body = JSON.stringify({ name, frames, page })
    if (sent >= MAX_PER_PAGE || reported.has(body)) return

    sent += 1
    reported.add(body)
    // Without cookies, so a report neither names anyone nor keeps them signed in.
    fetch(ENDPOINT, { method: 'POST', body, credentials: 'omit', keepalive: true }).catch(() => {})
  }

  // The message never leaves the browser: it can quote what is on the page.
  const report = (error, place = '') => {
    const name = error?.name || 'Error'
    if (ROUTINE.test(`${name}: ${error?.message}`)) return

    const frames = String(error?.stack || '')
      .split('\n')
      .filter(isOurs)
      .slice(0, 20)
    if (!frames.length && isOurs(place)) frames.push(place)
    if (frames.length) send(name, frames)
  }

  // Not addEventListener: Stimulus catches controller errors and calls only this.
  window.onerror = (_message, source, line, column, error) => report(error, `${source}:${line}:${column}`)
  window.addEventListener('unhandledrejection', event => report(event.reason))
  document.addEventListener('turbo:frame-missing', () => send('TurboFrameMissing', []))
  // A Turbo visit is a new page in the same document.
  document.addEventListener('turbo:load', () => (sent = 0))
  window.addEventListener('load', () => {
    if (!window.Stimulus && HTMLScriptElement.supports?.('importmap')) send('NotStarted', [])
  })
})()
