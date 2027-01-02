import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static values = { showWhenChecked: Boolean }
  static targets = ['trigger', 'content']

  toggle() {
    const hidden = this.showWhenCheckedValue ? !this.triggerTarget.checked : this.triggerTarget.checked
    this.contentTarget.hidden = hidden
    this.contentTarget.setAttribute('aria-hidden', hidden)
    // Hidden fields are disabled so they are neither autofilled nor submitted:
    // turning the option off must not send what was typed.
    this.contentTarget.querySelectorAll('input, select, textarea').forEach(field => {
      field.disabled = hidden
    })

    if (this.triggerTarget.matches('button, [role="button"]')) {
      this.triggerTarget.setAttribute('aria-expanded', String(!hidden))
    }
  }

  connect() {
    this.toggle()
  }
}
