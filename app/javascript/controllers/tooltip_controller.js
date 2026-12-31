import { Controller } from '@hotwired/stimulus'
import { computePosition, flip, shift, offset, autoUpdate } from '@floating-ui/dom'

// WCAG 1.4.13 Content on Hover or Focus — tooltip must be:
// - Dismissible: Escape hides the tooltip without moving focus
// - Hoverable: user can move cursor onto the tooltip without dismissing it
// - Persistent: stays visible until trigger loses hover/focus, user dismisses, or info is no longer valid
export default class extends Controller {
  static values = { content: String }

  initialize() {
    this.tooltip = null
    this.cleanup = null
    this.hideTimer = null
    this.tooltipId = `tooltip-${Math.random().toString(36).slice(2, 9)}`
    this.scheduleHide = this.scheduleHide.bind(this)
    this.cancelHide = this.cancelHide.bind(this)
    this.handleKeydown = this.handleKeydown.bind(this)
  }

  connect() {
    this.element.setAttribute('aria-describedby', this.tooltipId)
  }

  disconnect() {
    this.element.removeAttribute('aria-describedby')
    this.hide()
  }

  show() {
    this.cancelHide()
    if (this.tooltip) return

    this.tooltip = document.createElement('div')
    this.tooltip.className = 'floating-tooltip'
    this.tooltip.setAttribute('role', 'tooltip')
    this.tooltip.setAttribute('id', this.tooltipId)
    this.tooltip.textContent = this.contentValue
    document.body.appendChild(this.tooltip)

    // Hoverable: keep tooltip visible while cursor is over it
    this.tooltip.addEventListener('mouseenter', this.cancelHide)
    this.tooltip.addEventListener('mouseleave', this.scheduleHide)

    // Dismissible: Escape hides the tooltip
    document.addEventListener('keydown', this.handleKeydown)

    const tooltip = this.tooltip
    this.cleanup = autoUpdate(this.element, tooltip, () => {
      computePosition(this.element, tooltip, {
        placement: 'top',
        middleware: [offset(8), flip({ fallbackPlacements: ['bottom', 'left', 'right'] }), shift({ padding: 8 })]
      }).then(({ x, y }) => {
        if (this.tooltip !== tooltip) return

        Object.assign(tooltip.style, {
          left: `${x}px`,
          top: `${y}px`
        })
      })
    })
  }

  // Short debounce lets the cursor traverse the gap between trigger and tooltip without dismissing
  scheduleHide() {
    this.cancelHide()
    this.hideTimer = setTimeout(() => this.hide(), 100)
  }

  cancelHide() {
    if (this.hideTimer) {
      clearTimeout(this.hideTimer)
      this.hideTimer = null
    }
  }

  hide() {
    this.cancelHide()
    document.removeEventListener('keydown', this.handleKeydown)

    if (this.cleanup) {
      this.cleanup()
      this.cleanup = null
    }
    if (this.tooltip) {
      this.tooltip.remove()
      this.tooltip = null
    }
  }

  handleKeydown(event) {
    if (event.key === 'Escape') this.hide()
  }

  toggle() {
    if (this.tooltip) {
      this.hide()
    } else {
      this.show()
    }
  }
}
