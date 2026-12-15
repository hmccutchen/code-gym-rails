---
paths:
  - "app/controllers/exercise_additions_controller.rb"
  - "app/views/exercise_additions/**"
  - "app/javascript/controllers/exercise_addition_controller.js"
  - "spec/**/*exercise_addition*"
  - "app/controllers/{responses,dashboard,daily_exercises}_controller.rb"
  - "app/controllers/concerns/current_set_lookup.rb"
  - "app/models/stale_set_notice.rb"
  - "app/models/{daily_response,daily_exercise,concept_exposure_index,section_aids}.rb"
  - "app/models/exercise_section/**"
  - "app/helpers/{answer_scaffolds,section_status,self_rating}_helper.rb"
  - "app/views/responses/**"
  - "app/views/dashboard/**"
  - "app/javascript/controllers/{answer_form,parsons,comparison_answer,pseudocode_round,duck_thread,generating}_controller.js"
  - "app/javascript/code_gym/{draft_store,save_status,request}.js"
  - "app/assets/javascripts/code_gym_bootstrap.js"
  - "app/jobs/regenerate_exercise_job.rb"
  - "spec/**/*{response,dashboard,answer,submit,parsons,offline,draft,fold}*"
  - "app/models/problem_set_ingest.rb"
  - "app/views/shared/_duck_thread.html.erb"
  - "spec/**/*{daily_exercises,save_status}*"
---

# The answer form, saving and submitting

Each entry states what a change must not break. An entry that names a
`docs/decisions/` doc has its full reasoning, measurements and history there;
read it before changing that area.

- **One "answered" authority** (`docs/decisions/one-answered-authority.md`):
  `DailyResponse.answered?` and `#answer_for` delegate to the section kind:
  prose needs any text left after scaffold labels are removed, a design
  comparison needs a pick or a reason, and Parsons needs a saved complete
  permutation. The browser holds no copy of the rule; it shows the
  `answered_sections` and `submit_blocker` together from an eligible server
  reply. History, mastery and generation ask the same authority. The old
  10-character floor was removed on 2026-10-27. Prompts that discuss an
  answer after review read `#answer_in_words`, the kind's hook, which
  defaults to `answer_for`. `DailyResponse.normalize_answers` cleans and
  clips a plain answer to `UserText::MAX_ANSWER_LENGTH`; for a structured
  (`parts:`) answer it decodes first and cleans and clips each part, never
  the encoded string (`docs/code-notes/app/models/structured_answer.md`).
- **Answer scaffolds**: `pattern` and `architecture` ask for multi-part
  reasoning, so the generator returns an `answer_scaffold` — a short list of
  labels written for that specific question — inside the section's
  `problem_set` entry. A fresh textarea starts pre-filled with them; they are
  plain text in the same plain-string answer, so the user can delete or ignore
  them. Bounded on ingest (`ExerciseSection::MAX_SCAFFOLD_LABELS` /
  `MAX_SCAFFOLD_LABEL_LENGTH`) since it is provider output rendered into a
  form, and absent/unusable values fall back to the kind's `DEFAULT_SCAFFOLD`,
  so pre-scaffold rows render identically. `ResponsesController` normalizes on
  write: an answer that is nothing but labels stores as `""`, so reloading
  offers the scaffold again without storing its labels as the user's work.
  Other draft text remains intact; grading and read-only displays use
  `answer_for` (`docs/decisions/one-answered-authority.md`). A Guided
  Debugging stage is the exception to `DEFAULT_SCAFFOLD`: the kind owns the
  open stage's labels (`scaffold_labels`) and every stage's labels
  (`label_lines`, the one hook the base `substantive_answer` strips), and
  an untouched scaffold counts as blank, in the stage freeze and in
  `answer_starting_value`, so a stage of labels alone cannot be frozen.
  Labels are stripped only to decide presence; `answer_for` keeps them.
  A section that stores Guided steps has no scaffold
  (`GuidedSteps::Kind#scaffold_labels`): its steps take the labels' place.
- **One finish action** (`docs/decisions/one-finish-action.md`): Today has one
  Submit button in normal flow. `DailyResponse#submit_blocker` owns validity.
  Answer or rating edits disable Submit immediately. It enables only when
  the server confirms the visible draft with no blocker and the save, addition,
  stale-page, controls and submission guards allow it. Keep
  server-driven section statuses and hint locks in the quota-free form.
  Explicit JSON null clears a draft rating, missing keys preserve ratings,
  and invalid tokens are ignored (`DailyResponse#assign_draft_ratings`
  states it once). A polite live region beside Submit announces saving
  and ready once per change, and Submit keeps native `disabled`. A second click on a selected rating clears
  it. Submitted ratings are immutable. `ResponsesController#create` revalidates under lock and refuses a
  blocked submit with a 422 and saves nothing. It slices ratings to
  `answered_sections` when accepting a submission and the same click starts
  exactly one review. A refused or dropped submission restarts the draft
  autosave. After Add, `POST /responses/readiness` checks whether the visible
  draft matches stored state and provides a whole readiness reply. Incomplete
  reconciliation gets bounded read recovery. Keep structural reads free of
  draft writes and require explicit recovery when the drafts differ.
- **Offline answer saving** (`docs/decisions/offline-answer-saving.md`): The
  dashboard keeps unsent answers in `code_gym/draft_store` and restores them
  only when the stored `DailyResponse#draft_token` matches the rendered one,
  or when the copy's draft scope matches and the rendered answers equal one
  of the unconfirmed saves the copy lists. After Add, only extra fields the
  server snapshot declares exactly empty and unrated may be omitted from
  that comparison; original answers and the whole ratings map must match.
  The last tab to edit owns the copy.
  The shared queue retries only saves that got no reply. The answer form
  schedules one bounded retry for a transient HTTP failure on the current
  local autosave, through the same queue. A persistent failure keeps the
  draft and offers an explicit retry. Confirmed saves, submits, submitted
  dashboards and every signed-out page clear the copy. Submit stays manual
  and awaits server confirmation after offline edits.
- **Folding a section** (`docs/decisions/folding-a-section.md`): Each
  section is a native `<details>` the user folds by hand. It starts open on
  the answer form and folded on the submitted dashboard, so the review is
  what that page opens on; History's sections start open inside History's
  own closed disclosure. Nothing on the form folds automatically except
  reopening a folded, rated section when its answer is edited. The summary
  holds an `<h2>` (never `role="button"`) and the status from
  `SectionStatusHelper#section_status`. Folding is purely
  visual, nothing inside a section may require visibility, and fold state is
  not persisted.
- **No free-text feedback box**: the answer form once carried an "Anything
  to adjust next time?" field whose text was quoted into the next ten days'
  generation prompts with no instruction about what to do with it. It was
  removed rather than wired up: everything someone would type there has a
  structured home — kind weights and exclusions, difficulty targets and
  locks, drills, the language setting — and scenario taste is what the
  flavor pools vary. A control that quotes text into a prompt and hopes is
  worse than no control. `ResponsesController#create` ignores a
  `feedback_text` param, `recent_performance` carries no feedback, the
  prompt renders none, and the column is gone. The review's
  self-explanation box ("Break this fix into 2-3 steps") went the same way:
  it saved text to a column nothing read, with no grading and no AI call,
  so it was a notebook dressed as a feature. Its endpoint, script, styles
  and column are removed too.
- **Idempotent saves and frozen evidence**
  (`docs/decisions/idempotent-saves-and-frozen-evidence.md`):
  `ResponsesController#create` reloads every answer save under the response
  row lock; once submitted, answers, section ratings, concept tags and
  submission time are immutable, and a stale autosave gets `submitted: true`
  with nothing changed. A repeated submit returns the existing review URL.
  Each save carries `DailyExercise#draft_scope`, and a mismatched scope gets
  `409 "stale"` and writes nothing. Start over advances the scope's reset
  revision while deleting the response under the same locks, so late saves
  cannot recreate cleared answers.
- **One reviewed-response invariant**
  (`docs/decisions/one-reviewed-response-invariant.md`): No action destroys a
  reviewed response, since `ConceptMastery.record_review!` has already moved
  mastery off it. `DailyResponse#replace_blocker` states the rule once; start
  over and regenerate refuse on it, and `RegenerateExerciseJob` re-checks it
  under `DailyExercise#with_response_locked`. A review in flight
  (`#reviewing?`) blocks too; a claim past its stale window does not.
- **A held set stays current**: the owner decided it on 2026-11-18, and on
  2026-11-19 for #829 and the regenerate guard. Held-set lookup is unconditional in this branch;
  retirement awaits the merge prerequisites in
  `docs/decisions/pausing-generation.md`. The separate draft stale-banner
  retirement makes the former on path unconditional in this branch. Every action an open dashboard sends finds its set
  through the one lookup, `CurrentSetLookup#current_set`
  (`User#current_exercise!`), which carries a paused user's held set forward
  with the move and locks unchanged. Start over
  finds its response by id, so it moves the held set only when that is the
  response's own set. Regenerate posts the page's draft scope, refuses a
  missing or mismatched one before moving anything
  (`CurrentSetLookup#shown_set_at`), moves the held set only when it is
  the shown one, and checks the scope again under the locks where it takes
  the claim (`DailyExercise#claim_regeneration!`). The pseudocode critique
  refuses a missing or mismatched scope with autosave's 409 before creating,
  claiming or sending anything, and checks it again under the locks where it
  claims (`DailyResponse#claim_pseudocode_critique!`). Finding none answers
  `errors.set_not_current` with a 404 through `#render_set_not_current`,
  switch or no switch.
  `DashboardController#freshness` only reads (`User#current_exercise`),
  so freshness never writes. `DailyExercise.freshness_against(current:, scope:)` adds the
  `out_of_date` answer, which never reloads the page by itself, and every
  not-current reply carries `status: "not_current"` and `banner:`, the
  sentence from the locale key `User#out_of_date_notice(scope)` returns
  through `StaleSetNotice`; controllers translate it.
  `User#missing_set_state(manual_trigger:)` owns the shared account facts.
  `code_gym/request` turns that reply into one `code-gym:set-not-current`
  event, and `fresh_day_controller` shows the banner. The page reloads by
  itself on `stale`, from freshness or an answer save's 409, only while
  `saveStatus.unsaved()` is false. A 409 from an answer save carries the freshness reply's sentence. Reload and discard changes clears the tab's draft copy first.
  Unsent duck or explanation text counts through `watchUnsent`, never
  `watch`, so it never holds a reload gate. Detail is in
  `docs/code-notes/app/controllers/dashboard_controller.md`,
  `docs/code-notes/app/controllers/responses_controller.md`,
  `docs/code-notes/app/controllers/daily_exercises_controller.md`,
  `docs/code-notes/app/javascript/controllers/fresh_day_controller.md` and
  `docs/code-notes/app/models/user.md`.
- **An overrun set stays current**
  (`docs/decisions/pausing-generation.md`, "A running account's set left
  open past midnight"): the owner decided it on 2026-12-04 for #829. An open
  set stays current until it is submitted or a newer set exists, with no
  switch. `User#current_exercise` is the one answer for paused and running
  accounts: today's set, else `#overrun_exercise` (a running account's
  newest set, dated before today, unsubmitted or submitted today), else the
  held set. The overrun set is not moved while the account runs, and its
  response is dated with it, so a late submission counts for the set's own
  day. A manual pause re-dates an unsubmitted overrun set to the pause day,
  so the pause holds it; an automatic pause moves nothing. The dashboard
  shows it instead of starting generation until `ScheduledGeneration.due?`.
  Start over treats it as current; Regenerate is not offered on it.
- **Parsons input**: drag (SortableJS, CDN) is the primary reorder mechanism;
  up/down arrow buttons are injected by script only if that import fails or
  stalls for 3s. Because dragging is pointer-only, every block is focusable and
  reorderable with Ctrl+↑/↓ (bare ↑/↓ moves focus), with an `aria-live` status
  line announcing each move — that keyboard path, not the arrows, is what keeps
  the section answerable without a mouse.

Add preserves draft scope and increases the manifest revision. New submits
require both; old-tab partial autosaves remain valid. Active additions block
submit/reset/regeneration, with advisory-locked recovery before row locks.
Missing cards are inserted without replacing existing inputs. See
[On-demand additions](../../docs/decisions/on-demand-exercise-additions.md).
The Add sheet groups its choices by capability family, a choice whose family
differs from its kind's last in its family (`docs/decisions/capability-families.md`).

A Debugging section's open stage draft is its answer;
`POST /responses/debugging_stage` freezes the posted text into `debugging_stages`
under `DailyExercise#with_response_locked` and returns a named outcome. An
autosave names its page's stage (`response[stages]`), and a mismatch gets
autosave's 409; `draft_token` covers the frozen counts, and the draft scope
does not. Submit freezes the last open stage; Start over is refused once a
stage is frozen, and Regenerate is not. A Guided stage shows its
sub-prompts and hint, and the freeze reveals the next stage's hint with its
evidence. See
[System Design and Debugging](../../docs/decisions/system-design-and-debugging.md#stages).

- **Help used before submitting** (`docs/decisions/targeted-teaching.md`):
  `daily_responses.section_aids` holds, per active section, the hint and
  concept reference the learner opened and the Duck turns and clears. The page
  posts `response[aids]` with its next save, rating save, readiness check or
  submit; a toggle never starts a save, and the draft token, the draft copy
  and `submit_blocker` are unchanged. `SectionAids#merge_draft` only adds, and
  accepts `hint` and `reference` for active sections alone. Duck counts are
  never posted: submit reads them in `DailyExercise#duck_use_by_section` under
  `with_response_locked` and `#record_aids_on_submit` marks the record
  `recorded`. Nothing changes once the response is submitted, and a readiness
  check writes nothing. A reload, a tab closed offline or a second tab can
  lose an aid, and Start over and regeneration start the record empty; that
  under-recording is accepted (`docs/decisions/targeted-teaching.md`,
  `docs/code-notes/app/models/section_aids.md`).
