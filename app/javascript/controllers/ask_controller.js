import { Controller } from "@hotwired/stimulus"

// The thread is written by the server, including the question in flight and the
// bubble standing in for its answer, so nothing here has to reproduce them. What
// is left is keeping the newest message in view: an answer can arrive over a
// stream seconds after the page settled, and landing below the fold reads as
// nothing having happened.
export default class extends Controller {
  static targets = ["thread"]

  connect() {
    // Opening a conversation lands on its newest message, not its oldest.
    this.threadTarget.scrollTop = this.threadTarget.scrollHeight
    this.observer = new MutationObserver(() => this.followAlong())
    this.observer.observe(this.threadTarget, { childList: true, subtree: true })
  }

  disconnect() {
    this.observer?.disconnect()
  }

  // Only when the reader is already near the bottom. Dragging them down while
  // they are rereading an earlier answer would be worse than a missed one.
  followAlong() {
    const thread = this.threadTarget
    if (thread.scrollHeight - thread.scrollTop - thread.clientHeight < 160) {
      thread.scrollTop = thread.scrollHeight
    }
  }
}
