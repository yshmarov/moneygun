import { Controller } from '@hotwired/stimulus'
import { Turbo } from '@hotwired/turbo'

// Makes table rows clickable. Put data-controller="visitable" on the <table>
// and data-href on each <tr>. Clicks anywhere in the row navigate, except on
// genuine interactive elements (links, buttons, inputs). Modifier-clicks and
// middle-clicks open a new tab. Each row keeps a real link for keyboard/AT users.
export default class extends Controller {
  visit(event) {
    // auxclick also fires for the right button, which opens the context menu.
    if (event.button > 1) return
    const row = event.target.closest('tr[data-href]')
    if (!row) return
    if (event.target.closest('a, button, input, select, label, [role="button"]')) return

    const url = row.dataset.href
    if (event.metaKey || event.ctrlKey || event.button === 1) {
      window.open(url, '_blank')
    } else {
      Turbo.visit(url)
    }
  }
}
