import { Controller } from '@hotwired/stimulus'

const returnFocusTargets = new WeakMap()

export default class extends Controller {
  connect() {
    this.frame = this.element.closest('#modal')
    // The frame survives validation responses that replace the dialog.
    this.previouslyFocusedElement = returnFocusTargets.get(this.frame) || document.activeElement
    if (this.frame) returnFocusTargets.set(this.frame, this.previouslyFocusedElement)
    this.open()
  }

  hideOnSubmit(e) {
    if (e.detail.success) {
      this.close()
    }
  }

  open() {
    this.element.showModal()

    const focusable =
      this.element.querySelector('[aria-invalid="true"]') ||
      this.element.querySelector('[autofocus]') ||
      this.element.querySelector(
        'form:not([method="dialog"]) input:not([type="hidden"]):not([disabled]), form:not([method="dialog"]) textarea:not([disabled]), form:not([method="dialog"]) select:not([disabled])'
      )
    focusable?.focus({ preventScroll: true })
  }

  requestClose(event) {
    event?.preventDefault()
    if (!this.dispatch('before-close', { cancelable: true }).defaultPrevented) this.close()
  }

  close() {
    this.element.close()
  }

  handleClose() {
    if (this.frame) {
      returnFocusTargets.delete(this.frame)
      this.frame.removeAttribute('src')
      this.frame.replaceChildren()
    }

    const target = this.previouslyFocusedElement?.isConnected ? this.previouslyFocusedElement : document.getElementById('main-content')
    target?.focus()
  }

  trackMousedown(event) {
    this.mousedownTarget = event.target
  }

  clickOutside(event) {
    if (event.target === this.element && this.mousedownTarget === this.element) {
      this.requestClose()
    }
  }
}
