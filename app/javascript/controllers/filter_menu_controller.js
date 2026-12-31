import { Controller } from '@hotwired/stimulus'

// Excel-style multi-select filter inside a dropdown panel: "All" is ticked when
// every value is, indeterminate when some are, and toggles the visible ones.
// Search only hides rows, so ticked options it hides still submit on Apply.
export default class extends Controller {
  static targets = ['master', 'option', 'apply', 'search', 'status']
  static values = { noMatches: String }

  connect() {
    this.syncMaster()
  }

  toggleAll() {
    this.optionTargets.forEach(option => {
      if (!option.closest('label').hidden) option.checked = this.masterTarget.checked
    })
    this.syncMaster()
  }

  optionChanged() {
    this.syncMaster()
  }

  filter() {
    const terms = this.#normalize(this.searchTarget.value).trim().split(/\s+/)
    let matches = 0

    this.optionTargets.forEach(option => {
      const row = option.closest('label')
      row.hidden = !terms.every(term => this.#normalize(row.textContent).includes(term))
      if (!row.hidden) matches++
    })

    this.statusTarget.textContent = matches ? '' : this.noMatchesValue
  }

  resetSearch({ newState }) {
    if (newState !== 'closed' || !this.hasSearchTarget) return

    this.searchTarget.value = ''
    this.filter()
  }

  syncMaster() {
    const checked = this.checkedOptions.length
    const total = this.optionTargets.length
    this.masterTarget.checked = checked === total
    this.masterTarget.indeterminate = checked > 0 && checked < total
    this.applyTarget.disabled = checked === 0
  }

  // A full selection submits as "no filter", so values added later (a new
  // assignee) are included instead of silently filtered out.
  pruneFullSelection(event) {
    if (event.target !== this.element.closest('form')) return
    if (this.checkedOptions.length !== this.optionTargets.length) return

    const name = this.optionTargets[0].name
    event.formData.delete(name)
    event.formData.append(name, '')
  }

  get checkedOptions() {
    return this.optionTargets.filter(option => option.checked)
  }

  // So "elodie" finds "Élodie".
  #normalize(text) {
    return text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
  }
}
