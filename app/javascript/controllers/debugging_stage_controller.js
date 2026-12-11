// Design notes: docs/code-notes/app/javascript/controllers/debugging_stage_controller.md
import { Controller } from "@hotwired/stimulus"
import saveStatus from "code_gym/save_status"

export default class extends Controller {
  static targets = ["history", "open", "answer", "button", "controls", "status"]

  static values = { url: String, section: String, failedText: String, staleText: String }

  // Shares the answers line, so an autosave already queued lands before the stage freezes; quiet, so a refusal is never an unsaved change.
  async reveal() {
    if (this.buttonTarget.disabled) return
    this.buttonTarget.disabled = true
    this.answerTarget.readOnly = true
    this.statusTarget.textContent = ""
    this.answerTarget.dispatchEvent(new Event("input", { bubbles: true }))

    const result = await saveStatus.queue("debugging_stage", "POST", this.urlValue, () => this.body(), { line: "answers", quiet: true })
    const data = result.data
    this.answerTarget.readOnly = false

    if (result.ok && data?.status === "ok" && typeof data.frozen_html === "string" && typeof data.stage_html === "string" &&
        typeof data.draft === "string") {
      return this.showNextStage(data)
    }
    this.buttonTarget.disabled = false
    if (result.status === 409 && data?.status === "stale") return this.leaveStalePage(data)
    this.statusTarget.textContent = result.message || this.failedTextValue
  }

  body() {
    return { section: this.sectionValue, stage: this.answerTarget.dataset.stage, draft_scope: this.draftScope(),
             answers: { [this.sectionValue]: this.answerTarget.value } }
  }

  showNextStage(data) {
    this.historyTarget.insertAdjacentHTML("beforeend", data.frozen_html)
    this.openTarget.innerHTML = data.stage_html
    this.answerTarget.dataset.stage = String(data.stage)
    this.answerTarget.value = data.draft
    this.answerTarget.defaultValue = data.draft
    this.answerTarget.dispatchEvent(new Event("input", { bubbles: true }))
    if (data.final) this.controlsTarget.remove()
    else this.buttonTarget.disabled = false
  }

  leaveStalePage(data) {
    const stale = new CustomEvent("code-gym:stale-save", { cancelable: true, detail: { banner: data.banner, ignored: [] } })
    if (!window.dispatchEvent(stale)) return
    this.buttonTarget.disabled = true
    saveStatus.carry("debugging_stage", this.staleTextValue)
    saveStatus.reloadWhenSaved("debugging_stage", () => { this.statusTarget.textContent = this.staleTextValue })
  }

  draftScope() {
    return this.element.closest("[data-answer-form-draft-scope-value]")?.dataset.answerFormDraftScopeValue ?? ""
  }
}
