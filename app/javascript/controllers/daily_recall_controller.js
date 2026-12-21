// Design notes: docs/code-notes/app/javascript/controllers/daily_recall_controller.md
import { Controller } from "@hotwired/stimulus"
import request from "code_gym/request"

const ANSWER_FORM = '[data-controller~="answer-form"]'

export default class extends Controller {
  static targets = ["stem", "choices", "question", "feedback", "error", "skip", "done"]
  static values = { offerUrl: String, completeUrl: String, draftScope: String, failed: String, correct: String, incorrect: String }

  connect() {
    this.stopped = false
    this.practiceStarted = this.practiceStarted || this.alreadyPracticing()
    this.observePractice = (event) => {
      if (event.target.closest?.(ANSWER_FORM)) this.beginPractice(event)
    }
    this.practiceEvents = ["pointerdown", "focusin", "input", "change"]
    this.practiceEvents.forEach((name) => document.addEventListener(name, this.observePractice, true))
    this.offer()
  }

  disconnect() {
    this.stopped = true
    this.pressEnd?.abort()
    this.practiceEvents.forEach((name) => document.removeEventListener(name, this.observePractice, true))
  }

  alreadyPracticing() {
    const form = document.querySelector(ANSWER_FORM)
    return Boolean(window.CodeGymEarlyEdit?.dirty || form?.contains(document.activeElement) ||
      form?.querySelector('button[data-rating-for][aria-pressed="true"]') ||
      [...(form?.querySelectorAll("textarea[data-field]") || [])].some((area) => area.value !== area.defaultValue))
  }

  async offer() {
    await window.CodeGymBootstrap?.ready
    if (this.stopped || this.practiceStarted || this.alreadyPracticing()) return
    const result = await request.send("POST", this.offerUrlValue, { draft_scope: this.draftScopeValue })
    if (!result.ok || result.data?.status !== "offered") return
    this.recall = result.data.recall
    if (this.stopped || this.practiceStarted || this.alreadyPracticing()) return this.dismiss()
    const question = this.recall.question
    this.stemTarget.textContent = question.stem
    this.choicesTarget.replaceChildren(...question.choices.map((choice) => {
      const button = document.createElement("button")
      button.type = "button"
      button.className = "btn btn-ghost"
      button.dataset.action = "daily-recall#answer"
      button.dataset.choice = choice.id
      button.textContent = choice.text
      return button
    }))
    this.element.hidden = false
  }

  beginPractice(event) {
    if (this.practiceStarted) return
    this.practiceStarted = true
    this.complete("skipped")
    if (event.type === "pointerdown") this.hideUntilPressEnds()
    else this.collapseKeepingPlace()
  }

  // Collapsing during the press moves the control out from under the finger, so the card only turns invisible.
  hideUntilPressEnds() {
    this.element.style.visibility = "hidden"
    this.pressEnd = new AbortController()
    const collapse = () => this.collapseKeepingPlace()
    const ends = ["click", "pointercancel", "contextmenu"]
    ends.forEach((name) => document.addEventListener(name, collapse, { capture: true, signal: this.pressEnd.signal }))
  }

  collapseKeepingPlace() {
    this.pressEnd?.abort()
    const form = document.querySelector(ANSWER_FORM)
    const before = form.getBoundingClientRect().top
    this.element.hidden = true
    window.scrollBy({ top: form.getBoundingClientRect().top - before, behavior: "instant" })
  }

  answer(event) { this.complete("answered", event.currentTarget.dataset.choice) }

  uncertain() { this.complete("uncertain") }

  dismiss() {
    this.dismissed = true
    this.element.hidden = true
    this.complete("skipped")
  }

  async complete(status, choice) {
    if (!this.recall || this.completed || this.sending) return
    this.sending = true
    if (!this.practiceStarted) this.errorTarget.hidden = true
    this.questionTarget.querySelectorAll("button").forEach((button) => button.disabled = true)
    const result = await request.send("POST", this.completeUrlValue,
      { id: this.recall.id, date: this.recall.date, status: status, choice_id: choice }, { fallback: this.failedValue })
    this.sending = false
    if (result.ok) this.completed = true
    if (this.stopped || this.practiceStarted || this.dismissed) {
      if (!result.ok && status !== "skipped") this.complete("skipped")
      return
    }
    if (!result.ok) {
      if ([404, 409].includes(result.status) || result.signedOut || status === "skipped") {
        this.element.hidden = true
      } else {
        this.errorTarget.textContent = result.message
        this.errorTarget.hidden = false
        this.questionTarget.querySelectorAll("button").forEach((button) => button.disabled = false)
      }
      return
    }
    if (!result.data?.explanation) return this.element.hidden = true
    this.questionTarget.hidden = true
    this.skipTarget.hidden = true
    this.doneTarget.hidden = false
    const outcome = result.data.result === "correct" ? this.correctValue : result.data.result === "incorrect" ? this.incorrectValue : ""
    this.feedbackTarget.textContent = [outcome, result.data.explanation].filter(Boolean).join(" ")
    this.feedbackTarget.hidden = false
    this.feedbackTarget.focus()
  }
}
