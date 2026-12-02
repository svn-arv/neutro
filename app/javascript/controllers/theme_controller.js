import { Controller } from "@hotwired/stimulus"

// system → light → dark → system. What gets stored is the choice, not the theme
// it resolved to, so a machine that turns dark at sunset still carries the app
// with it. The same resolution runs inline in <head>; this is the half that can
// change it afterwards.
const ORDER = ["system", "light", "dark"]
const LABELS = {
  system: "Theme: matching your system",
  light: "Theme: light",
  dark: "Theme: dark"
}

export default class extends Controller {
  static targets = ["button", "icon"]

  connect() {
    this.query = window.matchMedia("(prefers-color-scheme: dark)")
    this.query.addEventListener("change", this.follow)
    this.render()
  }

  disconnect() {
    this.query.removeEventListener("change", this.follow)
  }

  cycle() {
    localStorage.setItem("theme", ORDER[(ORDER.indexOf(this.choice) + 1) % ORDER.length])
    this.render()
  }

  get choice() {
    const stored = localStorage.getItem("theme")
    return ORDER.includes(stored) ? stored : "system"
  }

  // Only while following along. An explicit choice outranks the machine.
  follow = () => {
    if (this.choice === "system") this.render()
  }

  render() {
    const choice = this.choice
    const dark = choice === "dark" || (choice === "system" && this.query.matches)

    document.documentElement.setAttribute("data-theme", dark ? "dark" : "light")
    this.buttonTarget.setAttribute("aria-label", LABELS[choice])
    this.buttonTarget.title = LABELS[choice]
    this.iconTargets.forEach((icon) => { icon.hidden = icon.dataset.choice !== choice })
  }
}
