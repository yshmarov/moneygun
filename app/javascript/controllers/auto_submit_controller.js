import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static targets = ['status']
  static classes = ['failure']
  static values = { pendingMessage: String, failureMessage: String }

  submit() {
    if (this.enabledControls) return
    this.element.requestSubmit()
  }

  submitStart() {
    this.enabledControls = [...this.element.elements].filter(control => !control.disabled)
    this.focusedControl = this.enabledControls.find(control => control === document.activeElement)
    this.enabledControls.forEach(control => (control.disabled = true))
    this.#showStatus(this.pendingMessageValue)
  }

  submitEnd(event) {
    if (!this.enabledControls) return

    this.enabledControls.forEach(control => (control.disabled = false))
    this.enabledControls = null
    this.#showStatus(event.detail.success ? '' : this.failureMessageValue, !event.detail.success)

    if (document.activeElement === document.body) this.focusedControl?.focus({ preventScroll: true })
  }

  #showStatus(message, failed = false) {
    this.statusTarget.textContent = message
    this.failureClasses.forEach(name => this.statusTarget.classList.toggle(name, failed))
  }
}
