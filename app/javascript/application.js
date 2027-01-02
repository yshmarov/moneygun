// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from '@hotwired/turbo'
import 'controllers'

// Dropdown menus are popovers; without this, browsers older than 2025 never open them.
if (!Object.hasOwn(HTMLElement.prototype, 'popover')) import('@oddbird/popover-polyfill')

// Custom turbo stream action: visit
// data-turbo-action="replace" replaces the current history entry.
Turbo.StreamActions.visit = function () {
  const action = this.getAttribute('data-turbo-action') || 'advance'
  Turbo.visit(this.target, { action })
}

import 'lexxy'
import '@rails/actiontext'
import 'turbo_confirm'

// Prevent Lexxy editor toolbar buttons from submitting parent forms.
// Lexxy uses <form method="dialog"> for its link popup, but nested forms are invalid
// HTML — the browser ignores the inner form, so the submit button falls through to the
// outer form. This is safe globally: editor toolbar buttons should never submit forms.
document.addEventListener(
  'submit',
  event => {
    if (event.submitter?.closest('lexxy-editor')) {
      event.preventDefault()
    }
  },
  true
)

if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('/service-worker', { scope: '/' })
}

// In standalone PWA mode the title bar already shows the app name,
// so strip the trailing " - AppName" suffix to avoid duplication.
if (window.matchMedia('(display-mode: standalone)').matches) {
  const strip = () => {
    const sep = document.title.lastIndexOf(' - ')
    if (sep > 0) document.title = document.title.substring(0, sep)
  }
  strip()
  document.addEventListener('turbo:render', strip)
}

// System tests wait while these are set. Turbo clears aria-busy between a
// form's redirect response and the visit it starts; data-turbo-loading spans
// that gap. Frame submissions have no gap and never fire turbo:load.
const root = document.documentElement
document.addEventListener('turbo:load', () => {
  root.removeAttribute('data-turbo-not-loaded')
  root.removeAttribute('data-turbo-loading')
})
document.addEventListener('turbo:submit-start', event => {
  if (!event.target.closest('turbo-frame')) root.setAttribute('data-turbo-loading', '')
})
document.addEventListener('turbo:submit-end', event => {
  if (!event.detail.fetchResponse?.redirected) root.removeAttribute('data-turbo-loading')
})
