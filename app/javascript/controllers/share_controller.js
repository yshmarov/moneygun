import { Controller } from '@hotwired/stimulus'

// Uses the Web Share API when available, falls back to copying the URL to clipboard.
// Usage:
//   <button data-controller="share"
//           data-share-title-value="Page title"
//           data-share-url-value="https://example.com/page">
//     Share
//   </button>
export default class extends Controller {
  static targets = ['label']
  static values = {
    title: String,
    url: { type: String, default: '' },
    successText: { type: String, default: '\u2713' },
    failureText: String
  }

  connect() {
    this.defaultLabelContent = this.hasLabelTarget ? this.labelTarget.innerHTML : null
  }

  disconnect() {
    clearTimeout(this.resetTimeout)
    if (this.hasLabelTarget) this.labelTarget.innerHTML = this.defaultLabelContent
  }

  async share() {
    const url = this.urlValue || window.location.href
    const title = this.titleValue

    if (navigator.share) {
      try {
        await navigator.share({ title, url })
      } catch {
        // User cancelled or share failed — ignore
      }
    } else {
      try {
        await navigator.clipboard.writeText(url)
        this.#showLabel(this.successTextValue)
      } catch {
        this.#showLabel(this.failureTextValue)
      }
    }
  }

  #showLabel(text) {
    if (!this.hasLabelTarget || !text) return

    this.labelTarget.textContent = text
    clearTimeout(this.resetTimeout)
    this.resetTimeout = setTimeout(() => {
      this.labelTarget.innerHTML = this.defaultLabelContent
    }, 2000)
  }
}
