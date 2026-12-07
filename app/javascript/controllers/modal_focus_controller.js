import { Controller } from "@hotwired/stimulus"

// Moves focus into a modal once Bootstrap has shown it. Bootstrap focuses the
// .modal element itself on open, so an autofocus attribute inside is ignored,
// and the move has to wait for shown.bs.modal. A destructive confirmation
// marks its Cancel as the target, so a reflexive Enter declines.
export default class extends Controller {
  static targets = ["initial"]

  connect() {
    this.focus = this.focus.bind(this)
    this.element.addEventListener("shown.bs.modal", this.focus)
  }

  disconnect() {
    this.element.removeEventListener("shown.bs.modal", this.focus)
  }

  focus() {
    if (this.hasInitialTarget) this.initialTarget.focus()
  }
}
