import { Controller } from "@hotwired/stimulus"

// A magazine's page: tick or clear every issue shown, say how many are
// ticked, and with shift tick the run from the last one ticked. The bar of
// buttons shows only while something is ticked.
export default class extends Controller {
  static targets = ["box", "count", "bar"]

  connect() { this.update() }

  all() { this.set(true) }

  none() { this.set(false) }

  set(checked) {
    this.boxTargets.forEach((box) => { box.checked = checked })
    this.update()
  }

  tick(event) {
    const boxes = this.boxTargets
    const at = boxes.indexOf(event.target)
    if (this.shift && this.last !== undefined) {
      const [from, to] = [at, this.last].sort((a, b) => a - b)
      boxes.slice(from, to + 1).forEach((box) => { box.checked = event.target.checked })
    }
    this.last = at
    this.update()
  }

  // A checkbox's change event doesn't say whether shift was held; the click
  // before it does.
  click(event) { this.shift = event.shiftKey }

  update() {
    const ticked = this.boxTargets.filter((box) => box.checked).length
    this.countTarget.textContent = ticked
    this.barTarget.hidden = ticked === 0
  }
}
