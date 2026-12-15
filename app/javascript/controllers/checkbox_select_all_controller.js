import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static targets = ['all', 'checkbox']

  connect() {
    this.refresh()
  }

  toggleAll() {
    this.checkboxTargets.forEach(checkbox => {
      checkbox.checked = this.allTarget.checked
    })
  }

  refresh() {
    const checked = this.checkboxTargets.filter(checkbox => checkbox.checked).length
    this.allTarget.checked = checked === this.checkboxTargets.length
    this.allTarget.indeterminate = checked > 0 && checked < this.checkboxTargets.length
  }
}
