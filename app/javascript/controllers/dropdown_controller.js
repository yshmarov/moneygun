import { Controller } from '@hotwired/stimulus'
import { computePosition, flip, shift, offset, size, autoUpdate } from '@floating-ui/dom'

let nextId = 0

// The menu is a popover its trigger opens, so the browser handles the top layer,
// outside clicks, Escape and returning focus. This controller only positions it
// and adds the keyboard model.
export default class extends Controller {
  static targets = ['trigger', 'menu']
  static values = {
    placement: { type: String, default: 'bottom-end' },
    // 'menu' is the ARIA action-menu keyboard model. 'disclosure' is for lists of
    // links and forms: Tab moves through the panel, and leaving it closes it.
    mode: { type: String, default: 'menu' }
  }

  connect() {
    this.menuTarget.id ||= `dropdown-${++nextId}`
    this.triggerTarget.setAttribute('popovertarget', this.menuTarget.id)
    this.triggerTarget.setAttribute('aria-expanded', 'false')
    this.isOpen = false

    this.triggerTarget.addEventListener('click', this.focusTrigger)
    this.menuTarget.addEventListener('beforetoggle', this.beforeToggle)
    this.menuTarget.addEventListener('mouseover', this.hover)
    this.element.addEventListener('keydown', this.navigate)
  }

  disconnect() {
    this.triggerTarget.removeEventListener('click', this.focusTrigger)
    this.menuTarget.removeEventListener('beforetoggle', this.beforeToggle)
    this.menuTarget.removeEventListener('mouseover', this.hover)
    this.element.removeEventListener('keydown', this.navigate)
    this.isOpen = false
    this.stopPositioning()
  }

  get isDisclosure() {
    return this.modeValue === 'disclosure'
  }

  // WebKit can activate a button without focusing it. The popover remembers
  // the previous focus when the button's default action opens it.
  focusTrigger = () => this.triggerTarget.focus({ preventScroll: true })

  beforeToggle = event => {
    this.isOpen = event.newState === 'open'
    this.triggerTarget.setAttribute('aria-expanded', String(this.isOpen))

    if (this.isOpen) {
      // The polyfill marks open panels with a class Turbo would otherwise clone.
      document.addEventListener('turbo:before-cache', this.close)
      // The menu has no size until the browser shows it; the next frame runs before paint.
      requestAnimationFrame(() => this.opened())
    } else {
      this.stopPositioning()
    }
  }

  opened() {
    if (!this.isOpen || this.cleanup) return

    const menu = this.menuTarget
    // Inside the page's scroll area, keep panels off the mobile dock below it.
    const boundary = this.element.closest('[data-dropdown-boundary]') || 'clippingAncestors'

    this.cleanup = autoUpdate(this.triggerTarget, menu, () => {
      computePosition(this.triggerTarget, menu, {
        placement: this.placementValue,
        strategy: 'fixed',
        middleware: [
          offset(4),
          flip({ boundary }),
          shift({ boundary, padding: 8 }),
          size({
            boundary,
            padding: 8,
            apply: ({ availableHeight }) => {
              menu.style.setProperty('--dropdown-available-height', `${Math.max(availableHeight, 0)}px`)
            }
          })
        ]
      }).then(({ x, y }) => {
        Object.assign(menu.style, { left: `${x}px`, top: `${y}px` })
      })
    })

    const current = menu.querySelector('[role="menuitem"][aria-current="true"]') || this.menuItems()[0]
    current?.focus()
  }

  stopPositioning() {
    document.removeEventListener('turbo:before-cache', this.close)
    this.cleanup?.()
    this.cleanup = null
  }

  close = () => {
    if (this.isOpen) this.menuTarget.hidePopover()
  }

  navigate = event => {
    if (!this.isOpen) return

    if (this.isDisclosure) {
      // WebKit can move focus to the page before it delivers a click on a
      // link, so dismiss on Tab leaving the panel and let clicks run natively.
      if (event.key === 'Tab') {
        requestAnimationFrame(() => {
          if (!this.element.contains(document.activeElement)) this.close()
        })
      }
      return
    }

    const items = this.menuItems()
    const index = items.indexOf(document.activeElement)
    const target = {
      ArrowDown: items[index + 1] || items[0],
      ArrowUp: items[index - 1] || items.at(-1),
      Home: items[0],
      End: items.at(-1)
    }[event.key]

    if (target) {
      event.preventDefault()
      target.focus()
    } else if (event.key === 'Tab') {
      this.close()
    }
  }

  hover = event => {
    const item = event.target.closest('[role="menuitem"]')
    if (item && item !== document.activeElement) item.focus()
  }

  menuItems() {
    return [...this.menuTarget.querySelectorAll('[role="menuitem"]:not([disabled])')]
  }
}
