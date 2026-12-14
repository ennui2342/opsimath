import { Controller } from "@hotwired/stimulus"

// Photographing a book to sell (docs/SELLING.md, step 1): each photo is
// shrunk on the phone (MAX_EDGE, JPEG) and uploaded at once, in order — the
// first starts the book — so "Next book" can go straight on to the next
// one while opsimath reads, identifies and prices this one in the
// background.
const MAX_EDGE = 2000

export default class extends Controller {
  static targets = ["input", "thumbs", "status", "done"]
  static values = { startUrl: String, photosUrlTemplate: String, submitUrlTemplate: String, editionId: String }

  connect() {
    this.reset()
  }

  reset() {
    this.itemId = null
    this.queue = Promise.resolve()
    this.pending = 0
    this.count = 0
    this.thumbsTarget.innerHTML = ""
    this.update()
  }

  pick() {
    const files = Array.from(this.inputTarget.files || [])
    this.inputTarget.value = ""
    files.forEach((file) => {
      this.pending++
      this.update()
      this.queue = this.queue.then(() => this.upload(file)).catch((e) => this.fail(e))
    })
  }

  async upload(file) {
    const blob = await this.shrink(file)
    const body = new FormData()
    body.append("photo", blob, file.name.replace(/\.\w+$/, "") + ".jpg")
    if (!this.itemId && this.editionIdValue) body.append("edition_id", this.editionIdValue)
    const url = this.itemId ? this.photosUrlTemplateValue.replace("ID", this.itemId) : this.startUrlValue
    const response = await fetch(url, { method: "POST", body, headers: { "X-CSRF-Token": this.csrf, Accept: "application/json" } })
    if (!response.ok) throw new Error(`upload failed (${response.status})`)
    const data = await response.json()
    this.itemId = data.id
    this.count = data.photos
    const img = document.createElement("img")
    img.src = data.thumb
    img.className = "aspect-square w-full rounded object-cover"
    this.thumbsTarget.appendChild(img)
    this.pending--
    this.update()
  }

  // Done with this book: off to be prepared; ready for the next.
  async next() {
    await this.queue
    if (!this.itemId) return
    await fetch(this.submitUrlTemplateValue.replace("ID", this.itemId), {
      method: "POST", headers: { "X-CSRF-Token": this.csrf, Accept: "application/json" },
    })
    this.reset()
    this.statusTarget.textContent = "Sent — it'll be in your review list in a minute. Next book."
  }

  fail(error) {
    this.pending = Math.max(0, this.pending - 1)
    this.update()
    this.statusTarget.textContent = `A photo didn't upload (${error.message}) — take it again.`
  }

  update() {
    this.doneTarget.disabled = this.count === 0 || this.pending > 0
    this.statusTarget.textContent = this.pending > 0
      ? `Uploading ${this.pending}…`
      : (this.count ? `${this.count} ${this.count === 1 ? "photo" : "photos"}` : "Cover first, then the spine with a finger alongside, back, the three edges, the copyright page, any damage.")
  }

  async shrink(file) {
    const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" })
    const scale = Math.min(1, MAX_EDGE / Math.max(bitmap.width, bitmap.height))
    const canvas = document.createElement("canvas")
    canvas.width = Math.round(bitmap.width * scale)
    canvas.height = Math.round(bitmap.height * scale)
    canvas.getContext("2d").drawImage(bitmap, 0, 0, canvas.width, canvas.height)
    return new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.85))
  }

  get csrf() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
