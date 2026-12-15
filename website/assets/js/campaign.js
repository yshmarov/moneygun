// Passes this page's campaign tags on to links into the application, which
// saves them with a new account. Nothing is stored in the browser.
;(() => {
  const script = document.currentScript
  const page = new URLSearchParams(location.search)
  const keys = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term'].filter(key => page.get(key))
  if (!page.get('utm_source')) return

  const app = new URL(script.dataset.appUrl)
  document.querySelectorAll('a[href]').forEach(link => {
    const url = new URL(link.href)
    if (url.origin !== app.origin) return

    keys.forEach(key => url.searchParams.set(key, page.get(key)))
    link.href = url.href
  })
})()
