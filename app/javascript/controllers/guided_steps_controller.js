// Design notes: docs/code-notes/app/javascript/controllers/guided_steps_controller.md
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["field", "choice", "written", "held", "heldNote"]

  static values = { prefix: String, lead: String }

  // Every step is editable before this module loads, so adopt anything already typed or picked.
  connect() {
    const picked = this.choiceTargets.some((radio) => radio.checked !== radio.defaultChecked)
    const typed = this.writtenTargets.some((area) => area.value !== area.defaultValue)
    if (picked || typed) this.compose()
    else if (this.fieldTarget.value !== this.fieldTarget.defaultValue) this.show()
  }

  show() {
    const parts = this.decode(this.fieldTarget.value)
    this.choiceTargets.forEach((radio) => { radio.checked = parts[radio.dataset.part] === radio.value })
    this.writtenTargets.forEach((area) => { area.value = parts[area.dataset.part] || "" })
    this.revealHeld()
  }

  // Matches GuidedSteps.held_ids: the later steps stay hidden until the lead step has an answer.
  revealHeld() {
    if (!this.hasLeadValue) return
    const held = this.valueFor(this.leadValue).trim() === ""
    this.heldTargets.forEach((step) => { step.hidden = held })
    this.heldNoteTargets.forEach((note) => { note.hidden = !held })
  }

  // Matches StructuredAnswer.encode: the steps in page order, only those with an answer.
  compose() {
    const parts = {}
    this.stepIds().forEach((id) => {
      const value = this.valueFor(id)
      if (value !== "") parts[id] = value
    })
    this.fieldTarget.value = Object.keys(parts).length ? this.prefixValue + JSON.stringify(parts) : ""
    this.fieldTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.revealHeld()
  }

  stepIds() {
    const ids = [...this.choiceTargets, ...this.writtenTargets]
      .sort((a, b) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1))
      .map((element) => element.dataset.part)
    return [...new Set(ids)]
  }

  valueFor(id) {
    const radio = this.choiceTargets.find((choice) => choice.dataset.part === id && choice.checked)
    if (radio) return radio.value
    const area = this.writtenTargets.find((written) => written.dataset.part === id)
    return area ? area.value : ""
  }

  decode(value) {
    const text = value.replace(/^\n/, "")
    if (!text.startsWith(this.prefixValue)) return {}
    try {
      const parsed = JSON.parse(text.slice(this.prefixValue.length))
      return parsed && typeof parsed === "object" ? parsed : {}
    } catch {
      return {}
    }
  }
}
