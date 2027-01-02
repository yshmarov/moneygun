import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  connect() {
    const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!timezone) return

    const secure = window.location.protocol === 'https:' ? '; Secure' : ''
    document.cookie = `timezone=${encodeURIComponent(timezone)}; path=/; SameSite=Lax${secure}`
  }
}
