import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static values = { timeout: Number }

  connect() {
    this.resume()
  }

  disconnect() {
    this.pause()
  }

  pause() {
    clearTimeout(this.timer)
  }

  resume() {
    this.pause()
    if (!this.hasTimeoutValue || this.element.matches(':hover, :focus-within')) return

    this.timer = setTimeout(() => this.dismiss(), this.timeoutValue)
  }

  dismiss() {
    this.element.remove()
  }
}
