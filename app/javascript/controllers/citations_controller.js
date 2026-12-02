import { Controller } from "@hotwired/stimulus"

// Clicking a [n] in an answer should make its source obvious. The anchor jump
// alone moves the pane without saying which card you landed on.
export default class extends Controller {
  static targets = ["thread", "evidence"]

  connect() {
    this.threadTarget.addEventListener("click", this.onClick)
  }

  disconnect() {
    this.threadTarget.removeEventListener("click", this.onClick)
    if (this.timeout) clearTimeout(this.timeout)
  }

  onClick = (event) => {
    const link = event.target.closest("a.citation")
    if (!link) return

    const source = this.evidenceTarget.querySelector(link.getAttribute("href"))
    if (!source) return

    event.preventDefault()
    this.evidenceTarget.querySelectorAll(".source.lit").forEach((el) => el.classList.remove("lit"))
    source.classList.add("lit")
    source.scrollIntoView({ behavior: "smooth", block: "center" })

    // The highlight is a pointer, not a state: it fades once you have looked.
    if (this.timeout) clearTimeout(this.timeout)
    this.timeout = setTimeout(() => source.classList.remove("lit"), 2600)
  }
}
