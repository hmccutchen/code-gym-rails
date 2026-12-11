// Design notes: docs/code-notes/app/javascript/controllers/debugging_stage_controller.md
import { Controller } from "@hotwired/stimulus"
import saveStatus from "code_gym/save_status"

export default class extends Controller {
  static targets = ["history", "open", "answer", "button", "controls", "status"]

  static values = { url: String, section: String, failedText: String }

  // Shares the answers line, so an autosave already queued lands before the stage freezes.
  async reveal() {
    if (this.buttonTarget.disabled) return
    this.buttonTarget.disabled = true
    this.answerTarget.readOnly = true
    this.statusTarget.textContent = ""

    const result = await saveStatus.queue("debugging_stage", "POST", this.urlValue, () => this.body(), { line: "answers" })
    const data = result.data
    this.answerTarget.readOnly = false

    if (result.ok && data?.status === "ok" && typeof data.stage_html === "string") return this.showNextStage(data)
    this.buttonTarget.disabled = false
    if (result.status === 409 && data?.status === "stale") return this.offerBanner(data)
    this.statusTarget.textContent = result.message || this.failedTextValue
  }

  body() {
    return { section: this.sectionValue, stage: this.answerTarget.dataset.stage, draft_scope: this.draftScope(),
             answers: { [this.sectionValue]: this.answerTarget.value } }
  }

  showNextStage(data) {
    const frozen = document.createElement("div")
    frozen.className = "debugging-stage"
    frozen.append(...this.openTarget.childNodes)
    const answer = document.createElement("div")
    answer.className = "answer-display"
    answer.textContent = this.answerTarget.value
    frozen.appendChild(answer)
    this.historyTarget.appendChild(frozen)

    this.openTarget.innerHTML = data.stage_html
    this.answerTarget.dataset.stage = String(data.stage)
    this.answerTarget.value = ""
    this.answerTarget.defaultValue = ""
    this.answerTarget.dispatchEvent(new Event("input", { bubbles: true }))
    if (data.final) this.controlsTarget.remove()
    else this.buttonTarget.disabled = false
  }

  offerBanner(data) {
    window.dispatchEvent(new CustomEvent("code-gym:stale-save", { cancelable: true, detail: { banner: data.banner, ignored: [] } }))
  }

  draftScope() {
    return this.element.closest("[data-answer-form-draft-scope-value]")?.dataset.answerFormDraftScopeValue ?? ""
  }
}
