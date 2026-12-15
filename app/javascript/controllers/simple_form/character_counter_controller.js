import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static targets = ['display']
  static values = {
    inputSelector: String,
    limit: Number
  }

  connect() {
    // The counter is a direct child of the field's wrapper, next to the input
    const wrapper = this.element.parentElement
    if (!wrapper) return

    const input = wrapper.querySelector(this.inputSelectorValue || 'input, textarea')
    if (!input) return

    this.input = input
    // Bind updateCount to preserve context for removeEventListener
    this.boundUpdateCount = this.updateCount.bind(this)
    this.updateCount()
    this.input.addEventListener('input', this.boundUpdateCount)
    this.input.addEventListener('change', this.boundUpdateCount)
  }

  disconnect() {
    if (this.input && this.boundUpdateCount) {
      this.input.removeEventListener('input', this.boundUpdateCount)
      this.input.removeEventListener('change', this.boundUpdateCount)
    }
  }

  updateCount() {
    if (!this.input) return

    const count = this.input.value.length
    const display = this.displayTarget

    if (this.hasLimitValue) {
      display.textContent = `${count}/${this.limitValue}`
      // Add error styling if over limit
      const isOverLimit = count > this.limitValue
      display.classList.toggle('text-error', isOverLimit)
      display.classList.toggle('text-base-content/70', !isOverLimit)
    } else {
      display.textContent = count.toString()
    }
  }
}
