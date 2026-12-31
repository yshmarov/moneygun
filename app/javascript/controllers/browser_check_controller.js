import { Controller } from '@hotwired/stimulus'

// Turbo keeps enforcing the first page's CSP nonce, so once the session and its nonce change (sign-out,
// cleared cookies) the inline script in shared/_browser_check is blocked on Turbo-rendered pages.
// Turbo only renders when these modules loaded, so between them every page gets the field.
export default class extends Controller {
  connect() {
    const form = this.element.closest('form')
    if (!form || form.elements.browser_check) return

    form.append(Object.assign(document.createElement('input'), { type: 'hidden', name: 'browser_check', value: '1' }))
  }
}
