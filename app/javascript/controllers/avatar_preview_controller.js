import { Controller } from '@hotwired/stimulus'

// Live-previews a freshly picked avatar inside the profile form: swaps the
// current avatar (image or initials fallback) for the selected file before
// the form is submitted. Shows a skeleton shimmer while the image decodes.
// The server remains the source of truth.
//
// Usage (rendered by app/views/shared/_avatar_input.html.erb):
//   div   data-controller="avatar-preview"
//   span  data-avatar-preview-target="current"    (current avatar or initials)
//   div   data-avatar-preview-target="skeleton"   (hidden daisyUI skeleton;
//         must be block-level or its size-* classes collapse to 0x0)
//   img   data-avatar-preview-target="image"      (hidden preview slot)
//   input data-avatar-preview-target="input"
//         data-action="change->avatar-preview#preview"
export default class extends Controller {
  static targets = ['input', 'image', 'current', 'skeleton']

  preview() {
    const file = this.inputTarget.files[0]
    if (!file || !file.type.startsWith('image/')) return

    this.currentTarget.classList.add('hidden')
    this.imageTarget.classList.add('hidden')
    this.skeletonTarget.classList.remove('hidden')

    this.imageTarget.onload = () => {
      URL.revokeObjectURL(this.imageTarget.src)
      this.skeletonTarget.classList.add('hidden')
      this.imageTarget.classList.remove('hidden')
    }
    this.imageTarget.onerror = () => {
      this.skeletonTarget.classList.add('hidden')
      this.currentTarget.classList.remove('hidden')
    }
    this.imageTarget.src = URL.createObjectURL(file)
  }
}
