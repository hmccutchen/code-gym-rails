// Design notes: docs/code-notes/app/javascript/controllers/answer_form_controller.md
import { Controller } from "@hotwired/stimulus"
import request from "code_gym/request"
import saveStatus from "code_gym/save_status"
import DraftCopy from "code_gym/draft_store"

const AUTOSAVE_DELAY_MS = 800
const RECOVERY_DELAY_MS = 1000
const TRANSIENT_FAILURES = [429, 500, 502, 503, 504]

export default class extends Controller {
  static targets = ["form", "sections", "submitButton", "nudge", "replaceButton", "retryButton", "recoveryNotice", "readinessStatus"]

  static values = {
    readinessUrl: String,
    retrySaving: String,
    retryChecking: String,
    draftChanged: String,
    answeredSections: Array,
    submitBlocker: String,
    draftScope: String,
    manifestRevision: Number,
    additionPending: Boolean,
    emptyUnratedSections: Array,
    draftToken: String,
    staleReloaded: String,
    submitting: String,
    submitLabel: String,
    savingStatus: String,
    readyStatus: String,
    generatingReview: String,
    submitFailed: String,
    savingOffline: String,
    submitOffline: String,
    reviewStartFailed: String,
    controlsNotReady: String,
    leaveHeld: String,
    reloadNow: String
  }

  connect() {
    this.textareas = [...this.formTarget.querySelectorAll("textarea[data-field]")]
    this.answered = new Set(this.answeredSectionsValue)
    this.blocker = this.submitBlockerValue || null
    this.saveTimer = null
    this.reviewRequested = false
    this.answersConfirmed = true
    this.readinessEpoch = (this.readinessEpoch || 0) + 1
    this.cancelRecovery()
    this.saveRequests ||= 0
    this.structureNeeded = false
    this.heldEdits = false
    this.additionPending = this.additionPendingValue
    this.announcedReadiness = undefined
    this.aids ||= {}

    this.ratings = {}
    this.formTarget.querySelectorAll("button.rating-btn.active").forEach((button) => {
      this.ratings[button.dataset.ratingFor] = button.dataset.rating
    })

    if (this.draft) this.draft.reconnect(this.draftTokenValue, this.draftScopeValue)
    else this.draft = new DraftCopy(this.draftTokenValue, this.draftScopeValue)
    this.offlineSubmit = false
    const restored = this.restoreDraft()

    saveStatus.watch(() => this.element.isConnected && (this.saveTimer !== null || this.recoveryTimer != null))
    saveStatus.watchUnsent(() => this.element.isConnected && this.heldEdits)
    if (restored || this.textareas.some((area) => area.value !== area.defaultValue)) this.autoSave()

    this.updateHints()
    this.updateSubmit()
    const modulesReady = window.CodeGymBootstrap?.ready ?? Promise.resolve()
    modulesReady.then(() => this.startAnnouncingReadiness())
  }

  startAnnouncingReadiness() {
    this.refreshConnectedControls()
    this.announcedReadiness = this.readinessState()
  }

  refreshConnectedControls() {
    if (!this.element.isConnected) return
    if (!this.formControllersConnected()) saveStatus.report("submit", this.controlsNotReadyValue)
    this.updateSubmit()
  }

  disconnect() {
    this.readinessEpoch++
    this.cancelRecovery()
    clearTimeout(this.saveTimer)
    this.saveTimer = null
  }

  // Safari bfcaches this no-store page anyway (every iOS home-screen launch), so reload a stale submitted form.
  pageShow(event) {
    if (event.persisted && this.reviewRequested) window.location.reload()
  }

  restoreDraft() {
    const draft = this.draft.restorable(this.rendered())
    if (!draft) return false
    let keptEarlyEdit = false
    this.textareas.filter((area) => area.dataset.draftRestore !== "off").forEach((area) => {
      const saved = draft.answers?.[area.dataset.field]
      if (typeof saved !== "string") return
      if (area.value !== area.defaultValue) {
        if (area.value !== saved) keptEarlyEdit = true
        return
      }
      area.value = saved
      area.dispatchEvent(new CustomEvent("answer-form:restored", { bubbles: true }))
    })
    Object.entries(draft.ratings || {}).forEach(([section, rating]) => this.showRating(section, rating))
    if (!keptEarlyEdit) this.draft.takeOverUnconfirmedSaves()
    return true
  }

  rendered() {
    const answers = {}
    this.textareas.forEach((area) => answers[area.dataset.field] = area.defaultValue)
    return { answers: answers, ratings: this.ratings, emptyUnratedSections: this.emptyUnratedSectionsValue }
  }

  onScreen(save = this.payload()) {
    return { answers: save.response.answers, ratings: save.response.section_ratings }
  }

  storeDraft() {
    if (this.formTarget.inert) return
    this.draft.store(this.onScreen())
  }

  settleDraft(data) {
    if (this.draft.settle(data?.draft_token, this.onScreen())) this.storeDraft()
  }

  nextSave() {
    if (!this.element.isConnected || this.formTarget.inert || this.submitHeld) return null
    const save = this.payload()
    this.draft.recordSend(this.onScreen(save))
    return save
  }

  isAnswered(textarea) {
    return this.answered.has(textarea.dataset.field)
  }

  applyServerState(data) {
    if (!Array.isArray(data?.answered_sections)) return
    this.answered = new Set(data.answered_sections)
    this.blocker = data.submit_blocker || null
    this.answersConfirmed = true
    this.updateSubmit()
    this.updateHints()
    this.refreshNudge()
    Object.entries(data.section_statuses || {}).forEach(([section, text]) => {
      const status = this.formTarget.querySelector(`.section-status[data-status-for="${section}"]`)
      if (status) status.textContent = text
    })
  }

  refreshNudge() {
    this.nudgeTarget.hidden = this.blocker === null
    if (this.blocker) this.nudgeTarget.textContent = this.nudgeTarget.dataset[this.blocker]
  }

  updateHints() {
    this.formTarget.querySelectorAll(".hint-slot[data-hint-for]").forEach((slot) => {
      const area = this.formTarget.querySelector(`textarea[data-field="${slot.dataset.hintFor}"]`)
      if (area) this.setHintLocked(slot, !this.isAnswered(area))
    })
  }

  setHintLocked(slot, locked) {
    slot.querySelector(".hint-locked").hidden = !locked
    const disclosure = slot.querySelector(":scope > details.hint")
    if (locked) disclosure?.remove()
    else if (!disclosure) slot.querySelector(".hint-locked").after(slot.querySelector("template").content.cloneNode(true))
  }

  payload(extra) {
    const answers = {}
    const stages = {}
    this.textareas.forEach((area) => answers[area.dataset.field] = area.value)
    this.textareas.filter((area) => area.dataset.stage).forEach((area) => stages[area.dataset.field] = area.dataset.stage)
    const staged = Object.keys(stages).length > 0 ? { stages: stages } : {}
    return { response: Object.assign({ answers: answers, section_ratings: { ...this.ratings }, draft_scope: this.draftScopeValue,
      manifest_revision: this.manifestRevisionValue, ...staged, ...this.aidsPayload() }, extra || {}) }
  }

  aidsPayload() {
    const sections = Object.keys(this.aids)
    if (sections.length === 0) return {}
    return { aids: Object.fromEntries(sections.map((section) => [section, [...this.aids[section]]])) }
  }

  noteAid(event) {
    const aid = event.target
    if (!aid.matches("details[data-section-aid]")) return
    if (aid.hasAttribute("data-section-aid-opened-by-page")) {
      if (!aid.open) aid.removeAttribute("data-section-aid-opened-by-page")
      return
    }
    if (!aid.open) return
    const section = aid.closest("details.section[data-section-fold]")?.dataset.sectionFold
    if (!section) return
    this.aids[section] ||= new Set()
    this.aids[section].add(aid.dataset.sectionAid)
  }

  reconcileStructure(data) {
    if (data.draft_scope !== this.draftScopeValue || data.manifest_revision < this.manifestRevisionValue || this.formTarget.inert) return false
    const missing = data.section_keys.filter((key) => !this.sectionsTarget.querySelector(`[data-section-fold="${key}"]`))
    if (missing.some((key) => !data.cards?.[key])) return false
    for (const key of missing) {
      this.sectionsTarget.insertAdjacentHTML("beforeend", data.cards[key])
      this.element.dispatchEvent(new CustomEvent("code-gym:sections-added", { bubbles: true }))
      this.formTarget.querySelectorAll(`button.rating-btn.active[data-rating-for="${key}"]`).forEach((button) => {
        this.ratings[key] = button.dataset.rating
      })
    }
    this.textareas = [...this.formTarget.querySelectorAll("textarea[data-field]")]
    const expanded = this.manifestRevisionValue !== data.manifest_revision
    this.manifestRevisionValue = data.manifest_revision
    if (expanded || this.structureNeeded) {
      this.structureNeeded = false
      this.invalidateReadiness()
      window.CodeGymBootstrap.controllersReady().then(() => {
        this.refreshConnectedControls()
        this.confirmReadiness()
      })
    }
    return true
  }

  async confirmReadiness(retrying = false) {
    if (!this.saveStateEligible() || !this.formControllersConnected() || !this.element.isConnected) return
    const epoch = ++this.readinessEpoch
    const payload = this.payload()
    const result = await request.send("POST", this.readinessUrlValue, payload, { fallback: this.submitFailedValue })
    if (epoch !== this.readinessEpoch || !this.saveStateEligible() || !this.element.isConnected) return
    if (result.ok && result.data?.draft_scope === this.draftScopeValue && result.data?.manifest_revision === this.manifestRevisionValue) {
      saveStatus.clear("readiness")
      if (result.data.submitted) return this.reloadWhenOtherSavesLand()
      if (result.data.matches_draft) {
        this.draft.confirm(result.data.draft_token, this.onScreen(payload))
        this.hideRecovery()
        this.applyServerState(result.data)
      } else {
        this.showRecovery("check", this.draftChangedValue)
      }
    } else if (result.status === 409 && result.data?.status === "manifest_changed") {
      this.refreshAdditions()
    } else if (result.status === 409 || result.status === 404) {
      this.stopSavingBehindBanner()
      saveStatus.report("readiness", result.message)
    } else if (!result.signedOut) {
      saveStatus.report("readiness", result.message)
      if (!retrying && (result.status === 0 || TRANSIENT_FAILURES.includes(result.status))) {
        this.scheduleRecovery(() => this.confirmReadiness(true))
      } else this.showRecovery("check")
    }
  }

  cancelRecovery() {
    clearTimeout(this.recoveryTimer)
    this.recoveryTimer = null
  }

  scheduleRecovery(recover) {
    this.cancelRecovery()
    this.recoveryTimer = setTimeout(() => {
      this.recoveryTimer = null
      if (this.element.isConnected && !this.submitHeld && !this.formTarget.inert) recover()
    }, RECOVERY_DELAY_MS)
  }

  hideRecovery() {
    this.retryButtonTarget.hidden = true
    this.recoveryNoticeTarget.hidden = true
    this.announceReadiness()
  }

  showRecovery(mode, message = "") {
    this.recoveryMode = mode
    this.retryButtonTarget.textContent = mode === "save" ? this.retrySavingValue : this.retryCheckingValue
    this.retryButtonTarget.hidden = false
    this.recoveryNoticeTarget.textContent = message
    this.recoveryNoticeTarget.hidden = !message
    this.announceReadiness()
  }

  retry() {
    if (this.submitHeld || this.formTarget.inert) return
    this.hideRecovery()
    if (this.recoveryMode === "save") this.sendSave()
    else if (this.structureNeeded) this.refreshAdditions()
    else this.confirmReadiness()
  }

  saveStateEligible() {
    return this.saveRequests === 0 && this.saveTimer === null && !saveStatus.queued("answers") && !this.formTarget.inert && !this.submitHeld
  }

  additionState(pending) {
    this.additionPending = pending
    this.updateSubmit()
    this.setReplaceButtonsDisabled(pending || this.formTarget.inert)
  }

  submitBlockedBy() {
    if (this.submitHeld) return "held"
    if (this.formTarget.inert) return "inert"
    if (!this.answersConfirmed) return "checking"
    if (this.blocker !== null) return "blocker"
    if (this.additionPending) return "addition"
    if (!this.formControllersConnected()) return "controls"
    return null
  }

  updateSubmit() {
    this.submitButtonTarget.disabled = this.submitBlockedBy() !== null
    this.announceReadiness()
  }

  readinessState() {
    if (!this.submitButtonTarget.disabled) return "ready"
    return this.submitBlockedBy() === "checking" && this.retryButtonTarget.hidden ? "saving" : "quiet"
  }

  announceReadiness() {
    if (this.announcedReadiness === undefined) return
    const state = this.readinessState()
    if (state === this.announcedReadiness) return
    this.announcedReadiness = state
    this.readinessStatusTarget.textContent = { ready: this.readyStatusValue, saving: this.savingStatusValue, quiet: "" }[state]
  }

  invalidateReadiness() {
    this.readinessEpoch++
    this.cancelRecovery()
    this.answersConfirmed = false
    this.updateSubmit()
  }

  refreshAdditions() {
    this.structureNeeded = true
    this.invalidateReadiness()
    this.element.dispatchEvent(new CustomEvent("answer-form:structure-needed"))
  }

  sendSave(retrying = false) {
    clearTimeout(this.saveTimer)
    this.saveTimer = null
    if (this.formTarget.inert) return
    this.invalidateReadiness()
    this.hideRecovery()
    this.storeDraft()
    if (this.submitHeld) {
      this.heldEdits = true
      return
    }
    this.saveRequests++
    saveStatus.queue("answers", "POST", this.formTarget.action, () => this.nextSave(), { latest: true, offline: () => this.offlineSentence() })
      .then(({ ok, status, data, skipped }) => {
        this.saveRequests--
        if (skipped || this.submitHeld || !this.element.isConnected) return
        if (ok) this.settleSubmitFailure()
        if (ok) this.settleDraft(data)
        if (!ok && status === 409 && data?.status === "stale") {
          this.draft.clearOwn()
          if (this.bannerTookStale(data, "answers")) return this.stopSavingBehindBanner()
          saveStatus.carry("answers", this.staleReloadedValue)
          return this.reloadWhenOtherSavesLand()
        }
        if (ok && data?.submitted && !this.formTarget.inert && !this.reviewRequested) {
          saveStatus.clear("readiness")
          this.draft.discard()
          return this.reloadWhenOtherSavesLand()
        }
        if (ok && data?.manifest_revision > this.manifestRevisionValue) {
          this.refreshAdditions()
        }
        if (ok && this.saveStateEligible()) {
          if (data?.manifest_revision < this.manifestRevisionValue) this.confirmReadiness()
          else if (data?.manifest_revision === this.manifestRevisionValue) {
            saveStatus.clear("readiness")
            this.hideRecovery()
            this.applyServerState(data)
          }
        }
        if (!ok && this.saveStateEligible()) {
          if (!retrying && TRANSIENT_FAILURES.includes(status)) this.scheduleRecovery(() => this.sendSave(true))
          else this.showRecovery("save")
        }
      })
  }

  reloadWhenOtherSavesLand() {
    this.leaveWhenOtherSavesLand(() => window.location.reload())
  }

  leaveWhenOtherSavesLand(leave, ...ignored) {
    this.readinessEpoch++
    this.cancelRecovery()
    this.submitHeld = true
    clearTimeout(this.saveTimer)
    this.saveTimer = null
    if (!this.formTarget.inert) this.freezeAnswers()
    return saveStatus.leaveWhenSaved(() => this.relockAndLeave(leave), () => this.holdForOtherSaves(), "answers", ...ignored)
  }

  bannerTookStale(data, ...ignored) {
    const stale = new CustomEvent("code-gym:stale-save", { cancelable: true, detail: { banner: data?.banner, ignored: ignored } })
    return !window.dispatchEvent(stale)
  }

  stopSavingBehindBanner() {
    this.readinessEpoch++
    this.cancelRecovery()
    this.heldEdits ||= !this.answersConfirmed
    this.submitHeld = true
    clearTimeout(this.saveTimer)
    this.saveTimer = null
    this.updateSubmit()
  }

  discardDraft() {
    this.stopSavingBehindBanner()
    this.draft.clearOwn()
    this.heldEdits = false
  }

  showStaleSubmitBehindBanner(result) {
    this.draft.clearOwn()
    saveStatus.report("submit", result.message)
    this.unlock()
    this.stopSavingBehindBanner()
  }

  relockAndLeave(leave) {
    this.formTarget.querySelectorAll("dialog[open]").forEach((dialog) => dialog.close())
    this.formTarget.inert = true
    this.element.dispatchEvent(new CustomEvent("answer-form:submission-state"))
    leave()
  }

  leaveAfterSubmit(result, stale) {
    this.startReview(result) || this.reloadAfterSubmit(result, stale)
  }

  autoSave() {
    this.invalidateReadiness()
    this.hideRecovery()
    this.storeDraft()
    if (this.submitHeld) {
      this.heldEdits = true
      return
    }
    clearTimeout(this.saveTimer)
    this.saveTimer = this.formTarget.inert ? null : setTimeout(() => this.sendSave(), AUTOSAVE_DELAY_MS)
  }

  change(event) {
    if (!this.answersConfirmed && event.target.closest("[data-field], [data-comparison-answer]")) this.sendSave()
  }

  input(event) {
    const field = event.target.closest("textarea[data-field], [data-comparison-answer]")
    if (!field) return
    if (field.dataset.field) this.reopenIfRated(field.dataset.field)
    this.autoSave()
  }

  reopenIfRated(section) {
    const fold = this.formTarget.querySelector(`details.section[data-section-fold="${section}"]`)
    if (fold && !fold.open && this.ratings[section]) fold.open = true
  }

  rate(event) {
    const button = event.target.closest("button[data-rating-for]")
    if (!button) return
    const rating = this.ratings[button.dataset.ratingFor] === button.dataset.rating ? null : button.dataset.rating
    this.showRating(button.dataset.ratingFor, rating)
    this.sendSave()
  }

  showRating(section, rating) {
    const buttons = [...this.formTarget.querySelectorAll(`button[data-rating-for="${section}"]`)]
    const chosen = buttons.find((button) => button.dataset.rating === rating)
    if (rating !== null && !chosen) return
    this.ratings[section] = rating
    buttons.forEach((other) => {
      other.classList.toggle("active", other === chosen)
      other.setAttribute("aria-pressed", other === chosen)
    })
  }

  requestReview(url) {
    const reviewForm = document.createElement("form")
    reviewForm.method = "post"
    reviewForm.action = url
    const token = document.createElement("input")
    token.type = "hidden"
    token.name = "authenticity_token"
    token.value = document.querySelector('meta[name="csrf-token"]')?.content ?? ""
    reviewForm.appendChild(token)
    document.body.appendChild(reviewForm)
    reviewForm.submit()
  }

  async submit(event) {
    event.preventDefault()
    if (this.submitButtonTarget.disabled || this.formTarget.inert || this.additionPending || this.submitHeld) return
    this.lockForSubmit()

    // A kind whose answer only reaches the hidden field through its own controller would otherwise submit the stale one.
    await window.CodeGymBootstrap?.ready
    if (!this.formControllersConnected()) {
      saveStatus.report("submit", this.controlsNotReadyValue)
      return this.unlock()
    }

    const result = await request.send("POST", this.formTarget.action, this.payload({ submit: "1" }), { fallback: this.submitFailedValue })
    if (result.status === 409 && ["manifest_changed", "addition_busy"].includes(result.data?.status)) {
      this.unlock()
      this.refreshAdditions()
      saveStatus.report("submit", result.message)
      return
    }
    if (result.ok) saveStatus.clear("submit")
    if (result.ok) this.draft.discard()
    const stale = result.status === 409
    if (stale && this.bannerTookStale(result.data)) return this.showStaleSubmitBehindBanner(result)
    if (result.ok || stale) return this.leaveWhenOtherSavesLand(() => this.leaveAfterSubmit(result, stale), "submit")

    const refused = result.status === 422 && Boolean(result.data?.submit_blocker)
    if (refused) {
      saveStatus.clear("submit")
      this.applyServerState(result.data)
    } else {
      this.offlineSubmit = result.status === 0
      saveStatus.report("submit", (this.offlineSubmit && this.draft.kept) ? this.submitOfflineValue : result.message)
    }
    this.unlock()
    if (refused) this.nudgeTarget.focus()
  }

  offlineSentence() {
    if (!this.draft.kept) return null
    return this.offlineSubmit ? this.submitOfflineValue : this.savingOfflineValue
  }

  settleSubmitFailure() {
    this.offlineSubmit = false
    saveStatus.clear("submit")
  }

  formControllersConnected() {
    return [...this.formTarget.querySelectorAll("[data-controller]")].every((element) =>
      element.dataset.controller.split(/\s+/).filter(Boolean).every((identifier) =>
        this.application.getControllerForElementAndIdentifier(element, identifier)))
  }

  lockForSubmit() {
    this.readinessEpoch++
    this.cancelRecovery()
    clearTimeout(this.saveTimer)
    this.saveTimer = null
    this.formTarget.inert = true
    this.element.dispatchEvent(new CustomEvent("answer-form:submission-state"))
    this.submitButtonTarget.disabled = true
    this.announceReadiness()
    this.setReplaceButtonsDisabled(true)
    this.submitButtonTarget.classList.add("btn-loading")
    this.submitButtonTarget.textContent = this.submittingValue
  }

  startReview(result) {
    const reviewUrl = result.ok ? result.data?.review_url : null
    if (!reviewUrl) return false
    this.submitButtonTarget.textContent = this.generatingReviewValue
    this.reviewRequested = true
    try {
      this.requestReview(reviewUrl)
      return true
    } catch (_) {
      this.reviewRequested = false
      return false
    }
  }

  // Stays inert behind the reload: restoring the form would queue an autosave of the refused payload.
  reloadAfterSubmit(result, stale) {
    if (!result.ok && !stale) return false
    this.draft.clearOwn()
    saveStatus.carry("answers", result.ok ? this.reviewStartFailedValue : this.staleReloadedValue)
    window.location.reload()
    return true
  }

  // Answers stay read-only, since the server would drop any edit now; the swap rows stay usable so the held save can land.
  freezeAnswers() {
    this.formTarget.inert = false
    this.formTarget.querySelectorAll(":scope > *, details.section > *").forEach((element) => {
      if (element !== this.sectionsTarget && !element.matches("details.section, summary, .daily-kind-swap")) element.inert = true
    })
    this.submitButtonTarget.disabled = true
    this.announceReadiness()
    this.setReplaceButtonsDisabled(true)
  }

  setReplaceButtonsDisabled(disabled) {
    this.replaceButtonTargets.forEach((button) => button.disabled = disabled)
  }

  holdForOtherSaves() {
    this.freezeAnswers()
    this.submitButtonTarget.classList.remove("btn-loading")
    this.submitButtonTarget.textContent = this.submitLabelValue
    this.showHeldNotice()
  }

  showHeldNotice() {
    if (this.element.querySelector("#leave-held")) return
    const notice = document.createElement("p")
    notice.className = "hint"
    notice.id = "leave-held"
    notice.setAttribute("role", "status")
    notice.textContent = `${this.leaveHeldValue} `
    const reload = document.createElement("button")
    reload.type = "button"
    reload.className = "btn btn-ghost btn-sm"
    reload.textContent = this.reloadNowValue
    reload.addEventListener("click", () => window.location.reload())
    notice.append(reload)
    this.formTarget.after(notice)
    notice.scrollIntoView({ block: "nearest" })
  }

  unlock() {
    this.formTarget.inert = false
    this.element.dispatchEvent(new CustomEvent("answer-form:submission-state"))
    this.submitButtonTarget.classList.remove("btn-loading")
    this.submitButtonTarget.textContent = this.submitLabelValue
    this.invalidateReadiness()
    this.setReplaceButtonsDisabled(Boolean(this.additionPending))
    this.autoSave()
  }
}
