---
paths:
  - "app/prompts/{learner_items_prompt,explanation_reply_prompt}.rb"
  - "app/models/{learner_notes,learner_note,learner_item,learner_items_reply,explanation_reply,note_question,explain_question,learner_extraction,learner_day}.rb"
  - "app/models/learner_item/merge.rb"
  - "app/models/reminder_offer.rb"
  - "app/models/reminder_offer/readable.rb"
  - "app/prompts/generation_prompt/reminder_guidance.rb"
  - "app/services/practice_generation/reminders.rb"
  - "app/services/judged_generation/reminder_claims.rb"
  - "app/jobs/{extract_learner_items,sweep_learner_notes}_job.rb"
  - "app/controllers/{learner_explanations,account_learner_items,account_learner_notes}_controller.rb"
  - "app/views/accounts/_learner_notes.html.erb"
  - "app/helpers/learner_notes_helper.rb"
  - "app/controllers/concerns/{learner_notes_gate,learner_note_questions}.rb"
  - "app/views/shared/{_learner_note,_learner_explanation,_learner_explanation_reply}.html.erb"
  - "app/javascript/controllers/learner_explanation_controller.js"
  - "spec/**/*learner*"
---

# Learner notes

Each entry states what a change must not break. The full decision, with its
reasoning, is `docs/decisions/learner-notes.md`; read it before changing
this area.

- **Off by default.** Nothing here runs unless `LearnerNotes.on_for?(user)`:
  the account's `learner_notes_enabled` setting on, and the account's own
  key. No environment variable is part of it. It is the one statement of that
  rule; the gate, the job, its queueing and `PracticeGeneration::Reminders`
  read it, and a view reads the gate's helpers. With the setting off, Today
  and every prompt are as they were before learner notes. An account with its
  own key still sees the Account page's setting, one whose setting is on
  without a key keeps its turn-off control, and the privacy page describes
  learner notes to everyone.
- **What may read notes and items.** `learner_notes_isolation_spec` names
  the files that may name `LearnerNote` or `LearnerItem`, or a
  `learner_note`/`learner_item` name inside a longer one.
  `PracticeGeneration` may call `forget_learner_note!` and nothing else of
  either, since it deletes a replaced set's note and reads nothing.
  `PracticeGeneration::Reminders` reads the open items for a new automatic
  set and closes the used ones, and reads no note. The extraction prompt
  and the reply boundary read only `LearnerItem`'s limits, never a row.
  Review, the judges, mastery, difficulty and planning read neither table.
- **Open reminders reach a new daily set.** Only
  `PracticeGeneration.capture` with `automatic` and no `replacing:` reads
  them, under the user row lock and only when `LearnerNotes.on_for?`. Add,
  a regeneration and immediate finding practice get none. `ReminderOffer.for`
  decides from values which ones the finished plan may read: nothing on a
  retention check, a section with a finding source or a bug hunt; only
  concepts the section can tag today (`DayHosts`); a misconception or a
  concept only with no assigned concept, or the same concept and bucket at
  `normal` with no review gap, and never while that concept is `paused` in
  mastery for that bucket (captured as `paused` on the reminder, which stays
  open); terms otherwise. A reminder never changes the
  kind, assignment, level, easing, size or format, and `ExerciseDraft` hands
  `DailyPlan` the context without them.
- **The model picks, the server checks.** `GenerationPrompt::ReminderGuidance`
  lists the offer and asks for a `reminders_used` array in the section. With
  no offer the prompt and schema are unchanged. `ReminderOffer#used_in` is
  the one rule for a claim that holds: offered references, the section's
  concept equal to a shaping reminder's, a term present as a whole term in
  the section's `scenario` or `question` (`ReminderOffer::SHOWN_FIELDS`, the
  fields the page prints for every kind), at most one shaping reminder and two terms.
  Ingest applies it to the draft or retry and `JudgedGeneration` to the
  delivered section; a bad claim never refuses the section. The field is a
  server stamp, taken off before any judge, log, solve record or stored set.
- **Used reminders close with the set.** `PracticeGeneration#commit_new`
  closes them as `used` in its own transaction, dated by the set, only while
  still open, and stores counts in `plan_notes["reminders"]`
  (`{"offered" => 3, "used" => {"term" => 1}}`), no key when nothing was
  offered. A superseded or duplicate set closes none.
- **The explanation is decided from values.** Pure `LearnerDay` and
  `ExplainQuestion` choose the default and state of the explain box from
  values `LearnerNoteQuestions` reads once per request. `NoteQuestion`
  decodes saved question keys for historical notes and extraction.
  There is no pre-submission note input or save step on Submit.
- **The extraction prompt is pure.** `LearnerItemsPrompt` takes values the
  job built: each active section through `SectionContext.render` (no answer
  key), the answer cut to 2,000 characters, the duck turns cut to 1,000 each,
  the day's note and explanation, open items without ids (only those still
  open on the owner's local date, `LearnerItem.still_open`, the rule the
  Account page lists by) and earlier labels.
  It is never sent a review, a rating, `ConceptMastery`, a server stamp or
  another day's text. Every label reaches it as data through
  `UserText.labelled`, and the worst case, every label at its limit, stays
  within `LearnerItemsPrompt::MAX_ITEMS_BLOCK_CHARS`. It asks for a label
  under `LearnerItemsPrompt::LABEL_TARGET_LENGTH` (140) characters stating in
  the third person what the engineer asked or wrote, never addressing them
  and never a verdict; the boundary's hard limit stays
  `LearnerItem::MAX_LABEL_LENGTH` (160). Its kind triggers, label wording,
  reading rules, report-a-repeat and refine-only-when-new lines are each
  pinned by a snapshot.
- **The reply is checked at the boundary.** `LearnerItemsReply.parse` is
  pure: it drops an item of an unknown kind (a strength included), a concept
  outside the owner's buckets, a label over `LearnerItem::MAX_LABEL_LENGTH`
  or on two lines (never cut), a bad term, and an item with no valid
  evidence. The server stamps each reference with the set's date and ignores
  any id or date in the reply. The reply is parsed with `log_raw: false`.
  `LearnerItemsReply::MAX_REPLY_CHARS` (a repeat of every open item plus a
  day's new items, every field at its limit) sets the call's token cap in
  `CallProfiles`, so raising a limit raises the cap.
- **One writer of items.** `LearnerItem.merge!` takes the user row lock,
  expires overdue open rows, then applies the five merge rules in order:
  collapse matching items inside the reply; let an open item with the same
  key absorb its repeat (evidence capped at 5, the note and explanation
  references dated on the row's oldest evidence date kept, the label's
  source, and the rest newest first whatever their source, the day in `came_up_on`, a moved
  expiry, its own label kept); count repeats apart from new items and drop
  new items past `LearnerItem::MAX_NEW_PER_DAY` as `over_limit`; hold back a
  match for an item used in the last 30 days (a term outright, another kind
  keeps only evidence from the shaped set onward) as `recently_used`; insert
  with `returned_after` when the key was dismissed and is still kept; then
  displace past `LearnerItem::MAX_OPEN`. A unique violation merges into the
  existing open row. The matching key is `LearnerItem.matching_key` alone.
  Deleting a row keeps no record, so a deleted item holds nothing back.
- **The call after submission.** `ExtractLearnerItemsJob` runs on
  `provider_calls` at `JobPriority::BACKGROUND`, with `user_id:` in its
  arguments so account deletion finds a waiting fallback. A set has two
  triggers: the fallback, scheduled at submit for the later of local
  midnight and an hour after, and one early run, after the explanation's
  save or at submit on a day with no explain question. Each run takes an
  `AdvisoryLock` claim on the set and re-reads the set's ledger and the note
  row inside `uncached`; a fallback that finds the claim held queues itself
  again. The ledger is `LearnerExtraction`: text-free counts in
  `plan_notes["learner_extraction"]` on the `DailyExercise`, written under
  the user share lock and the exercise row lock, merging only that key. The
  job never creates a note row. The no-call checks run in order (learner
  notes off for the account, `KeyHold.holds?`, nothing to read) and each
  closes the set with no attempt counted. The attempt is saved before the
  call leaves, so a worker that dies mid-call has spent it. An early run
  calls only at zero attempts and closes the set only on success; the
  fallback calls below two and closes the set before its call leaves. The
  merge takes a `still_there:` check from the job, called under the user row
  lock, and writes no item citing a note or explanation deleted during the
  call, and nothing once the set was replaced or Delete all stamped the
  set's ledger `forgotten_at` after the call read it (Delete all stamps every
  set of the account, creating the ledger where it is missing); for those the merge
  returns `:replaced` and the job leaves the ledger alone. A set or account deleted
  mid-call is logged, never raised. An extraction failure never touches
  `generation_account_failures`. Its log line carries counts only.
- **The reply to an explanation.** `ExplanationReplyPrompt` takes only the
  concept's name, the question's phrasing and the explanation: no review
  text, answer key, answer, duck turn, note, item, other day or
  `ConceptMastery`. Its system prompt carries the five reply rules, and a
  correct explanation gets a null `correction`. `ExplanationReply.parse`
  accepts one `sound` line and a `correction` line or null, each at most
  `ExplanationReply::MAX_LENGTH` characters; anything else is a failed call.
  The purpose is `explanation_reply` (250-token cap, the default read
  timeout, no caching, each provider's default route). The reply is the
  provider's words, so extraction and generation never read it.
  `POST /learner_explanation/reply` makes no call with the setting off or without the
  account's own key; the key hold does not stop it, and a failure never
  counts toward the hold. A failure is worded by `ProviderFailureText` on
  the `explanation_reply` surface (`ProviderFailureRendering`, so a
  `SetupError` is logged at error level), and the JSON carries its
  `failure` kind beside the box's html. Under the exercise and note row locks it takes the
  `reply_requested_at` claim and counts the attempt on the set's ledger,
  calls outside the locks, and stores the parsed reply only while its claim
  holds. The saved box carries the note id and `LearnerNote#explanation_stamp`,
  and the request posts them back; a pair that no longer matches gets a 409
  with the whole box as it is now, checked before the claim (no attempt
  spent) and again after the call. Two attempts at most per set, kept even when the explanation is
  deleted: the page shows Try again once, and a third request is refused. A
  note deleted during the call gets the no-explanation refusal as JSON,
  never a 404 page. The box asks for the reply when a saved box that has not
  asked yet connects. A box left waiting on another request's claim (rendered
  with `replyPending`) reads `GET /learner_explanation/reply_status`, which
  takes no claim, spends no attempt and makes no call, waiting 1 second and
  doubling to at most 30, until the box settles or `REPLY_CLAIM_STALE_AFTER`
  has passed, when it reveals the waiting box's hidden Try again; a status
  read answered with an error and no box stops the reads and shows its
  message beside that Try again, while one that gets no answer keeps reading. A save moves focus to the new box's heading and Try
  again to the new reply (`tabindex="-1"`); the reply asked for on load
  moves no focus. Results are announced only through
  `#learner-explanation-announcer`, a live region outside the markup a save
  or a reply replaces, and Try again is enabled again when the request gets
  no answer; for the request a box sends when it connects, the waiting box's
  hidden Try again is revealed.
- **A replaced set starts with no note.** Regenerating a set
  (`PracticeGeneration#commit_replacement`) and Start over
  (`DailyExercise#start_over!`) delete the day's note row in the same
  transaction as their own change, through `LearnerNote.forget_set!`, which
  deletes every item citing that date's `note` or `explanation`, even one
  with other evidence; regeneration replaces `plan_notes` and Start over
  drops the ledger's key, so the set's counts start fresh. Explanation
  saves post the page's draft scope and submitted response id. Start over
  advances the draft scope and deletes the response
  (`DailyExercise#start_over!`), so a page from before it is refused.
  An extraction run
  carries the response it was queued for and stops when that response was
  replaced; `LearnerExtraction.count_attempt!` and `.close!` check it again
  under the ledger's locks, so a run never writes the replacement's ledger.
- **The Account section.** Shown while the setting is offered or the account
  has rows. Delete all shows whenever the account has any learner row,
  including rows the lists leave out (expired, or used or dismissed more than
  30 days ago), and the privacy page says what is listed. Every action takes the user row lock (`LearnerItem.under_owner_lock`).
  "I've got this" (`LearnerItem.dismiss!`) closes an open item as `dismissed`
  with the owner's local date and refuses a closed one. Deleting a note or an
  explanation deletes every item that cited it, even one with other
  evidence, and deletes the row once neither is left; Delete all deletes
  every row and item. No empty marker stays: the set's ledger says it was
  read, and the action discards any extraction still waiting for that set
  (`ExtractLearnerItemsJob.discard_waiting`). Deleting keeps no record.
  Each "I've got this" and Delete button names its item's label, or the
  note or explanation and its date, in an `aria-label` from the
  `accounts.learner_notes.*_label` locale keys. The page reads no
  `ConceptMastery`, and its fixed copy names no tier, score or level.
- **Retention.** `SweepLearnerNotesJob` (daily, `default`) first expires
  overdue open items under each owner's row lock, by the owner's local date
  (`closed_on` is the expiry date), then deletes notes past
  `LearnerNote::KEPT_FOR` by their set's date and closed items past
  `LearnerItem::KEPT_AFTER_CLOSE` after `closed_on`, so an inactive
  account's items still go. The privacy page reads
  both, the look-back window and the open-item limit from
  `PrivacyNotice.facts`, so a change to one changes the page. It
  always shows the learner notes lines, whatever the reader's setting.
- **Duck turns in the extraction prompt** pass through `UserText.defanged`,
  so a duck reply carrying engineer tags never reads as the engineer's words.
  They come from `DuckThread#turns_for`, role and content only, so a duck
  turn's stored `point` label never reaches the extraction.
