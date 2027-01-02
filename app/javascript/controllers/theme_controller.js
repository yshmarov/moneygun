import { Controller } from '@hotwired/stimulus'

// Persists the user's color scheme choice (light / dark / system) to localStorage
// and applies it to <html data-theme>. The matching inline script in the <head>
// applies the saved value before paint; this controller keeps the picker in sync
// and reacts to clicks. "system" stores nothing and is resolved to the OS
// preference here, so an explicit data-theme is always set — daisyUI's
// prefers-color-scheme rule would otherwise override an explicit light choice
// on a dark OS.
const KEY = 'color-scheme'
const THEMES = { light: 'linear-light', dark: 'linear-dark' }

export default class extends Controller {
  static targets = ['option']

  connect() {
    this.prefersDark = window.matchMedia('(prefers-color-scheme: dark)')
    this.onSystemChange = () => {
      if (!localStorage.getItem(KEY)) this.apply('system')
    }
    this.prefersDark.addEventListener('change', this.onSystemChange)
    this.refresh()
  }

  disconnect() {
    this.prefersDark.removeEventListener('change', this.onSystemChange)
  }

  select(event) {
    const scheme = event.params.scheme

    if (scheme === 'system') {
      localStorage.removeItem(KEY)
    } else {
      localStorage.setItem(KEY, scheme)
    }

    this.apply(scheme)
    this.refresh()
  }

  apply(scheme) {
    const resolved = THEMES[scheme] ? scheme : this.prefersDark.matches ? 'dark' : 'light'
    document.documentElement.setAttribute('data-theme', THEMES[resolved])
  }

  refresh() {
    const current = localStorage.getItem(KEY) || 'system'

    this.optionTargets.forEach(option => {
      const active = option.dataset.themeSchemeParam === current
      option.setAttribute('aria-pressed', active ? 'true' : 'false')
    })
  }
}
