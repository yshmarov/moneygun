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
    successText: { type: String, default: '\u2713' }
  }

  disconnect() {
    clearTimeout(this.resetTimeout)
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
      await navigator.clipboard.writeText(url)
      if (this.hasLabelTarget) {
        const original = this.labelTarget.innerHTML
        this.labelTarget.textContent = this.successTextValue
        clearTimeout(this.resetTimeout)
        this.resetTimeout = setTimeout(() => {
          this.labelTarget.innerHTML = original
        }, 2000)
      }
    }
  }
}
