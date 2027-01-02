import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static values = {
    dirty: { type: Boolean, default: false },
    message: String
  }

  connect() {
    this.submitting = false
  }

  markDirty() {
    this.dirtyValue = true
  }

  beforeClose(event) {
    if (this.isDirty && !window.confirm(this.messageValue)) event.preventDefault()
  }

  beforeUnload(event) {
    if (this.isDirty) event.preventDefault()
  }

  beforeVisit(event) {
    // Turbo promotes a completed frame response after the replacement form connects.
    if (this.element.closest('turbo-frame')?.src === event.detail.url && window.location.href === event.detail.url) return

    if (this.isDirty && !window.confirm(this.messageValue)) event.preventDefault()
  }

  // A promoted frame visit happens after its old form has already been removed.
  beforeFrameNavigation(event) {
    if (!this.isDirty || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    const link = event.target.closest('a[href]')
    const frame = this.element.closest('turbo-frame')
    if (!link || !frame || link.hasAttribute('download') || (link.target && link.target !== '_self')) return

    const target = link.dataset.turboFrame || link.closest('turbo-frame')?.id
    if (target !== frame.id) return

    if (window.confirm(this.messageValue)) {
      this.dirtyValue = false
    } else {
      event.preventDefault()
      event.stopImmediatePropagation()
    }
  }

  submitStart() {
    this.submitting = true
  }

  submitEnd(event) {
    this.submitting = false
    if (event.detail.success) this.dirtyValue = false
  }

  get isDirty() {
    return !this.submitting && this.dirtyValue
  }
}
