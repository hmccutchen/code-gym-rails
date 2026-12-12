# app/javascript/controllers/answer_form_controller.js

## What it owns

The dashboard's answer form: autosave, the hint lock, the
self-rating buttons, the submit nudge, and the submit-then-review chain.

## The controller wraps the form, not the form alone

The completion action sits outside the form in the markup, so the
controller's element wraps both and the form itself is a target.
Everything that reads the form's own contents goes through `formTarget`, which
is also what `inert` is set on.

## The server decides; the page shows its answer

`answeredSections` and `submitBlocker` arrive as Stimulus values and are
replaced together by eligible autosave or readiness replies. A reply that
predates pending edits does not replace the live state. The controller never judges an answer
itself. That rule is the project's, not this file's, and it is why the
hint lock, completion action and nudge all read the same two fields.

## The submit button is not a submit button

`javascript_importmap_tags` emits a module script, which is deferred, so there
is a window between the page rendering and this controller connecting. The
form's textareas carry real `name` attributes and the form posts to a real
endpoint, so a `type="submit"` click in that window would natively submit the
day and land the browser on raw JSON. The button is `type="button"` instead,
and its click reaches the controller as an action. No other control in the
form can submit it natively either: the rating buttons are `type="button"` too
and an answer field is a textarea, where Enter inserts a newline.

The form still carries `submit->answer-form#submit`. Nothing dispatches that
event today, and the action exists so a field added later cannot post the day
around this controller.

The "One finish action" decision (`docs/decisions/one-finish-action.md`)
uses the server's blocker to render and update the disabled state. Each answer
or rating edit invalidates readiness synchronously. Only a successful reply
for the mounted manifest, with no later scheduled or queued answer save,
confirms it again. The queue resolves reply callbacks before starting its next
save, so the existing timer and queue checks also reject late acknowledgements.
A blur only flushes unconfirmed edits, so leaving an already acknowledged
textarea cannot disable Submit during its click. Structured answer controllers
emit input when they update their hidden fields. Failed or offline saves leave
Submit disabled. A transient HTTP failure on the current local autosave gets
one retry after a second through the serialized answers queue. New edits and
leaving or holding the form cancel the retry. If the failure persists, Retry
saving sends the visible draft. No browser rule interprets the
answer or rating content. Initially rendered valid work is confirmed unless
restoration or early typing needs saving. Submit also requires the existing
form-controller connection check. The bootstrap-ready callback refreshes that
gate and reports the existing controls-not-ready message if a module never
connected. Raw comparison-control input invalidates readiness even before its
controller can compose the hidden answer; connection then composes and saves
the actual pick before Submit can enable. The rendered addition-pending value
keeps Submit disabled before the Add controller's first poll.

A selected rating toggles to an explicit null clear. The payload and local
draft retain that null; omission continues to mean preserve. Restoring a clear
unselects the rendered buttons before autosaving it. Editing answer text keeps
its rating. Submit rechecks its own disabled state, holds, and Add before
posting the answers and ratings for server validation.

## Readiness announcement

`readinessStatus` is a visually hidden polite live region beside Submit.
`announceReadiness` writes it only when the state changes, so a run of
keystrokes says "Saving your answers." once and the confirming reply says
"Ready to submit." once. `submitBlockedBy` names the one reason Submit is
disabled, or null, and is the only list of those reasons: `updateSubmit` sets
`disabled` from it, and `readinessState` maps it. Submit enabled is ready; the
"checking" reason (unconfirmed edits on an editable, unheld form) with no Retry
button showing is saving; anything else empties the region, because the nudge,
the recovery notice and the save banner already speak for blockers, failures,
holds and stale pages. Since the Retry button is part of that state,
`showRecovery` and `hideRecovery` both announce again: a new edit after a
failed save hides Retry and starts a save, and the region then says it is
saving.

The page load writes nothing, so opening Today is silent even on a saved draft
that is already complete and rated. Submit starts disabled there until the
nested controllers connect, so `connect` clears the last announced state and
`startAnnouncingReadiness`, run once the modules are ready, enables Submit
first and only then records the state as the baseline. Whatever state the load itself
reached, including the save of a restored local draft, is part of that
baseline and is not announced. Later changes, such as the refresh after Add,
are announced.

Submit keeps native `disabled` rather than `aria-disabled`. A disabled button
leaves the tab order, and Enter or Space cannot reach the click handler, so a
keyboard user cannot press a Submit that would be refused. The live region
now says when the button becomes usable, which was the reason to consider
`aria-disabled`. Switching would also need a second readiness guard in
`submit` and would change what more than fifty system-spec assertions check.

Readiness coordination stays in this controller (#872). It reads and writes
the save timer, the queue count, the recovery timer, the hold flags, the
draft copy and the form's inert state, so a separate module would need all
of them passed in and handed back, which spreads one state machine over two
files without removing any of it.

## Delegated listeners

Input, change and rating clicks are Stimulus actions on the form rather than
listeners bound per element. The Parsons and design-comparison answer scripts
write their hidden textarea and dispatch a bubbling `input` event, which is
what makes delegation equivalent to the per-textarea binding it replaces.

## An answer typed before the controller connected

The modules are deferred, so a user can type into a textarea while the page is
still only parsed HTML. No `input` event survives to `connect()`, so without a
check the answer would sit in the field unsaved until the user touched it
again.

`connect()` therefore compares each textarea's `value` with its
`defaultValue`. A textarea's `defaultValue` is its server-rendered content
exactly, so any difference means someone typed in the gap, and the controller
schedules a save the same way an `input` event would. `code_gym_bootstrap.js`
covers the other half — it keeps `pending()` true across that gap so
pull-to-refresh cannot reload over the edit — and its code note has the whole
picture.

`spec/system/deferred_module_spec.rb` stalls the module assets, types an
answer, and expects it saved. Without the `defaultValue` check no save is ever
scheduled, so the example times out.

## Submit waits for the page's controllers

A permitted Submit click reads each section's hidden field. A kind whose answer only reaches that field through its own controller
— the design comparison's pick and reason — would post the previous answer if
the click landed before that controller connected. So `submit()` awaits
`CodeGymBootstrap.ready`, which resolves once every controller on the page
has connected and the early-edit recorder has been settled. The click is
deferred, never dropped.

`ready` is not proof that they connected, though. It gives up after a timeout
(`app/javascript/application.js`) so that an early edit cannot stay pending
for the life of the page, and a module that fails to load or takes longer than
that would then leave its hidden field stale. So once `ready` settles,
`submit()` checks every controller inside the form itself. If any is missing,
it posts nothing, shows `dashboard.exercise.controls_not_ready` in the save
banner and gives the form back. The check covers every controller in the form,
not only the ones that write a hidden field, because a module that never
arrived means the page needs a reload. `spec/system/deferred_module_spec.rb` answers the
missing comparison module with a 404 and expects the stale pick to stay
unsubmitted.

## A stale refusal under the out-of-date banner

Before a stale autosave or submit reloads the page, the form raises a
cancelable `code-gym:stale-save` window event carrying the reply's `banner`
sentence. An autosave asks the banner to ignore that `answers` save when
checking for unsaved work. `fresh_day_controller` cancels it under `STALE_SET_BANNER`
when `saveStatus.unsaved()` holds or its banner already shows, and shows the
banner. The form then clears its own draft copy and stops autosaving
(`stopSavingBehindBanner`), so unsent duck or explanation text stays on the
page until the person presses the banner's button. A refused submit is reported under `submit` and the form unlocks.
When nobody cancels the event, which is always the case with the switch
off, the reload below runs as before.

A passive freshness banner also stops sending answers and disables Submit.
An unconfirmed edit whose timer is canceled remains marked by `heldEdits`.
Further editable answer or rating changes still update the local draft and
that marker. The existing `watchUnsent` hook reports these edits without a
pending timer, so Reload warns before discarding them and does not wait for a
save that cannot run. Queued answer work checks the hold before sending;
explicit discard clears the marker as well as the owned draft.

The banner's "Reload and discard changes" raises `code-gym:discard-draft`
right before it reloads, and `#discardDraft` clears the copy this tab owns.
Without it, a refused edit to a held set that the reload carries forward
under the same scope and token would be restored and autosaved by the
reloaded page.

## Leaving the page waits for other saves

Every way the form leaves the page by itself goes through
`saveStatus.settled`: the submit, before it starts the review or reloads
after a 409, and the autosave's two reloads, for a 409 saying the set
changed and for a reply saying another tab submitted. Another control may
still have a save queued, such as a daily card's swap waiting behind the
other card's, or a save that failed and is waiting for a retry; leaving
would drop it. When nothing is pending and no other key has a failure,
`settled` resolves at once, so a normal submit leaves as before.

Each of those leaves goes through `leaveWhenOtherSavesLand`, which sets
`submitHeld` first, so `autoSave` and `sendSave` do nothing from then on, and
the reply to an autosave already on the wire is ignored, so a late
`submitted: true` can't start a reload that competes with the armed leave: the
page is about to leave, and the server would ignore an edit to a submitted
response or one for a replaced set. It also calls `freezeAnswers` at once,
before the gate answers, unless the form is already inert from a submit:
every answer, rating and section control becomes `inert`, so no edit can be
made during the wait and then dropped by the leave. Each section's summary
and the daily cards' swap rows stay usable, so the save that blocks the page
can be retried, and Submit is disabled. Generate new set and Start over
(`replaceButton` targets) are disabled too, here and in `lockForSubmit`, and
`unlock` turns them back on: they sit right beside Submit in the side column,
and either one, landing after the submit commits, would replace or delete the
day just submitted. When the gate holds,
`holdForOtherSaves` applies the same freeze (to a submit's form too) and adds
a notice with a Reload button right after the form, in the main column, then
scrolls it into view, since it lands at the end of the answers, often below
the screen. It sits with the answers rather than in the side column, so on a
desktop it stays beside the frozen form it explains. When the armed leave finally runs, `relockAndLeave`
closes any open dialog in the form first (a daily card's swap sheet), then
makes the whole form inert again, swap rows included, so no new swap can be
queued while the review POST or the reload is on its way. The close comes
first because a modal dialog inside a subtree that turns inert would stay on
screen with nothing in it reachable. The leave stays armed in `save_status`: once the
retried save lands, the held submit goes on to the review, and a held
autosave reload reloads. The `answers` and `submit` keys are ignored,
because the submit carries every answer. `docs/code-notes/app/javascript/code_gym/save_status.md`
lists which paths use the gate and which deliberately don't.

## The copy on the device

The copy of the unsent answers, and every rule about when it is restored,
rewritten or cleared, live in `code_gym/draft_store`'s `DraftCopy`; its code
note has them. The controller builds one on its first connect and calls
`reconnect()` on it on every later connect, each time with the token and
draft scope the server rendered, and hands it plain data: the answers and
ratings on screen (`onScreen()`) on every edit and every save attempt, and
the ones the server rendered (`rendered()`, the textareas' `defaultValue`)
when it connects. The rendered values also carry the server-computed empty,
unrated persisted baseline used for appended-field recovery; display scaffolds
do not become a client-side answered rule. The controller keeps the parts
that touch the page.

`restoreDraft()` asks the copy for the stored answers and ratings it may
restore and puts them into the fields. A restored field is skipped when its value already differs from
what the server rendered, since that is text typed before the controller
connected. A field marked `data-draft-restore="off"` is never restored, so a
kind opts out in its own answer partial rather than here. Parsons does: its
blocks are rendered in the server's order, and each move saves at once. A
restored design comparison is told through the bubbling
`answer-form:restored` event, and its own controller also checks on connect,
because either controller can connect first.

When the restore kept an edit typed before the controller connected, a field
whose value differs from both what the server rendered and the copy, the
screen is this tab's own, so `restoreDraft()` doesn't hand the copy's list of
unconfirmed saves to the page. A field the restore never touches, such as
Parsons, doesn't count, since the copy's list is still the saves of the
answers it restored.

`storeDraft()` writes nothing while the form is inert, during a submit or a
leave. `nextSave()` records each attempt with the copy, because the queue
reads the body again on every retry, and `settleDraft()` hands an ok reply's
token to it and rewrites the copy when the answers on screen moved on during
the save.

## Submitting offline

A submit that got no reply shows `submitOffline` instead of the generic
failure and leaves Submit enabled. It still restarts the autosave, because no
reply can also mean the server committed the submit and only the reply was
lost; that autosave comes back `submitted: true` and reloads into the
submitted page. While the connection is down, that autosave's retry carries
the same `submitOffline` sentence (`offlineSentence()`, read on every failed
attempt, so a retry already waiting when Submit fails switches too), so the banner keeps
saying the answers were not submitted rather than switching to the
saving-offline one. The first save that lands clears both. A submit is never
queued: it saves the answers and returns the review URL, and the page then
posts that URL as a separate request that starts the billed review, so a
queued submit would start a review later, out of the user's sight.

Both sentences promise the answers are kept on this device, so they show only
when the last write to `draft_store` succeeded (the copy's `kept`). With storage
blocked or full, the retry shows the generic failure and an offline submit
the generic submit failure.

## Clearing the copy

A stale refusal clears the copy only if this tab owns it (`clearOwn`), and an
ok save reply clears it inside `settle`; `draft_store.md` says why both leave
a newer tab's copy alone. A successful submit, and a reply saying the day is
already submitted, clear it whoever wrote it (`discard`), since the day is
finished.

## Incremental additions

`reconcileStructure` checks scope, revision and submission state before
inserting missing section cards. It preserves existing nodes, input values,
ratings, folds and duck drafts. It adopts the rendered ratings on newly
inserted cards and rescans answer fields before advancing the manifest
revision. A successful autosave that names a newer manifest requests a
structure refresh so the form can mount the cards and check readiness.

After the cards and controllers are present, `confirmReadiness` posts the
visible draft to the read-only readiness endpoint. It applies the whole
server reply only when `matches_draft` is true and there is no superseding
edit, save, structural change or hold. A mismatch keeps the visible work
and offers Check readiness again, with guidance to reload or edit. A
transient read failure gets one delayed retry before that explicit action
appears. A changed scope takes the stale-page path. The Add status poll
provides the cards and owns the busy indicator, including operation expiry.
Readiness confirmation compares the draft without writing answers. An eligible
matching reply clears only a local copy with the same scope and exact captured
contents, and adopts its server draft token for subsequent offline edits.
Different local work remains untouched. A current successful save or readiness confirmation
clears any earlier readiness failure. A readiness reply reporting a submitted
day clears that failure before waiting to reload, so the old error cannot
hold navigation.

`CodeGymBootstrap.controllersReady` reuses the bounded initial connection wait
for added cards before refreshing the readiness gate. A module still absent
after that wait leaves Submit disabled with reload guidance, without an ongoing
observer. `code-gym:sections-added` lets the existing
Mermaid and code-lines controllers initialize their new descendants. Add
requests and new submissions carry the current revision as well as scope.
A `manifest_changed` or `addition_busy` submit reply unlocks the form,
refreshes additions and shows the refusal without discarding drafts,
reloading or submitting again.

`additionState` disables Submit and replacement controls while generation is
pending. A held submit keeps the sections wrapper itself non-inert so Swap
recovery controls remain reachable; the existing traversal still makes each
section's answer content inert. The sibling Add picker remains locked during
that hold. Reconciliation never reconnects the whole form or replaces its
DraftCopy.

## Help opened before submitting

`noteAid` records which help a learner opened on each section: the teaching
hint (`data-section-aid="hint"`) and the concept reference
(`data-section-aid="reference"`). `this.aids` maps each section key, read
from the enclosing `details.section[data-section-fold]`, to a Set of those
tokens. It lasts for the page's lifetime and is never cleared, and a
reconnect keeps it. Closing a card removes nothing from it, and the server's merge
only adds, so resending the same tokens is harmless. `payload()` adds
`aids: {section: [...]}` only when something was opened. Other disclosures
inside a section, such as the architecture section's own reference, the code
review schema and the diagram, carry no `data-section-aid` and are part of
the exercise, so they are not counted.

The action is `toggle->answer-form#noteAid:capture` on the form. A
`<details>` element's `toggle` event does not bubble, so a plain action on
the form would never hear it. The capture phase runs from the form down to
the target, so one action covers every card, including cards that
`reconcileStructure` inserts after Add and hints that `setHintLocked` clones
from their `<template>`.

The concept reference can be rendered open by the server on first exposure,
and browsers fire `toggle` for a `<details>` parsed or inserted with `open`.
That open was the page's, not the learner's, so the partial marks it with
`data-section-aid-opened-by-page`. `noteAid` skips any toggle while that
attribute is present and removes it when the card closes, so a later reopen
by the learner counts. This was the owner's choice (CG-03.2, Q1-a).
In Chromium the toggle for a card rendered open usually fires before the
controller connects, so the check matters only when that toggle arrives
late. `spec/system/section_aids_spec.rb` sends the toggle itself after the
controller connects, so removing the check fails that spec.

`noteAid` never starts a save. Opening a hint is not an edit, and a save on
toggle would invalidate readiness, rewrite the draft copy and change when
Submit enables. The aids ride along with the next autosave, rating save,
readiness check or submit, since all of them build their body from
`payload()`, and a queued retry rebuilds it at send time. `onScreen()` and
the draft copy leave aids out, so the draft-token and restore rules are
unchanged.

The cost is some under-recording, which was accepted:

- A help opened after the last save is lost if the learner reloads, closes
  the tab or navigates away before another save or the submit.
- The draft copy on the device doesn't hold aids, so a tab closed while
  offline loses them. A queued retry in the same tab keeps them.
- Help opened in one tab is lost if another tab submits the day.
