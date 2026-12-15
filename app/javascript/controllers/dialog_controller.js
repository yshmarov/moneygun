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
    document.body.classList.add('overflow-hidden')

    const focusable = this.element.querySelector(
      'input:not([type="hidden"]):not([disabled]), textarea:not([disabled]), select:not([disabled]), a[href], button:not([disabled])'
    )
    if (focusable) {
      focusable.focus()
    }
  }

  close() {
    this.element.close()
  }

  handleClose() {
    document.body.classList.remove('overflow-hidden')

    if (this.frame) {
      returnFocusTargets.delete(this.frame)
      this.frame.removeAttribute('src')
      this.frame.replaceChildren()
    }

    // Restore focus to the element that opened the modal
    const target = this.previouslyFocusedElement?.isConnected ? this.previouslyFocusedElement : document.getElementById('main-content')
    target?.focus()
  }

  trackMousedown(event) {
    this.mousedownTarget = event.target
  }

  clickOutside(event) {
    if (event.target === this.element && this.mousedownTarget === this.element) {
      this.close()
    }
  }
}
