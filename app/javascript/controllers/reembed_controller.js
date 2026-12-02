import { Controller } from "@hotwired/stimulus"

// The rebuild is the most expensive thing in the app to set off, and it degrades
// search for everyone in the organization while it runs. data-turbo-confirm is
// window.confirm: one line of text, no room to say what it costs.
export default class extends Controller {
  static targets = ["dialog", "form"]

  open(event) {
    event.preventDefault()
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  confirm() {
    this.dialogTarget.close()
    this.formTarget.requestSubmit()
  }
}
