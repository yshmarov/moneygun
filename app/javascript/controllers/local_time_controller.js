import { Controller } from '@hotwired/stimulus'

// Replaces the local-time npm package.
// Reads the UTC datetime attribute and formats it in the user's local timezone.
//
// Usage:
//   <time datetime="2026-02-17T10:00:00Z"
//         data-controller="local-time"
//         data-local-time-format-value="short">
//     Feb 17, 2026
//   </time>
export default class extends Controller {
  static values = { format: { type: String, default: 'short' } }

  connect() {
    this.update()
  }

  update() {
    const date = new Date(this.element.dateTime)
    if (isNaN(date)) return

    this.element.textContent = this.formatDate(date)
  }

  formatDate(date) {
    // The page language, not the browser's: a French page read in an English browser stays French.
    const locale = this.element.closest('[lang]')?.lang || undefined

    if (this.formatValue === 'long') {
      return date.toLocaleString(locale, {
        year: 'numeric',
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit'
      })
    }

    if (this.formatValue === 'weekday') {
      return date.toLocaleString(locale, {
        weekday: 'long',
        month: 'long',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit'
      })
    }

    if (this.formatValue === 'short_time') {
      return date.toLocaleString(locale, {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit'
      })
    }

    return date.toLocaleDateString(locale, {
      year: 'numeric',
      month: 'short',
      day: 'numeric'
    })
  }
}
