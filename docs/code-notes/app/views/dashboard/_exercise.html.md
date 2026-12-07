# app/views/dashboard/_exercise.html.erb

## Two columns

The day is a main column and a side column after it (`.today-main`,
`.today-side`). The main column holds the answer form,
or the submitted day's answers and review. The side column holds the submit
row and then the regenerate row, or only the regenerate row on a submitted
day. Coming after the main column keeps Submit after the last answer in tab
order. On a phone the side column is the end of the page, so nothing renders
twice and the swap sheet's `.regenerate-row form button` stays the one
button it means. At 900px and wider it sits beside the answers
(`docs/code-notes/app/assets/stylesheets/pages/today.md`). The regenerate row
is `dashboard/_regenerate_row`, rendered once in either state.

## Daily workload

The form has no numbered quota or progress bar. Each exercise retains its
heading, disclosure, saved status and hint lock. Add follows the exercises;
Submit is the single completion action. Submitted and History headings keep
their existing numbering. The submitted view can still show a historical
learner note as read-only text and offer the concept explanation.

## Answer form

The form always POSTs, never PATCHes: `ResponsesController#create` serializes
saves and repeated submits under the response lock. The controller sends both
through fetch.

## The controller

`data-controller="answer-form"` is on the two-column wrapper, since the
form is in the main column and the submit button and
the nudge are in the side column;
`docs/code-notes/app/javascript/controllers/answer_form_controller.md` covers
why the form is a target, why the submit button is `type="button"` rather
than a submit button, and why the input, change and rating listeners are
delegated actions. The IIFE the inline
script needed is gone with it.

## staleReloaded

This sentence is carried across the reload that a refused save triggers. It
has to describe a page that has already come back, so it is used instead of
the server's message, which asks for the refresh this script performs on its
own.

## Answer completion

The page never judges an answer. It starts from the answered sections and
submit blocker the server rendered on the form, and replaces both with a
current autosave or readiness reply (`applyServerState`). Holding no copy of the rules is the point:
the browser and the server can't disagree about what counts, and the rules
aren't published to the page. The hint lock, the
status lines and the nudge follow the latest save, not each keystroke.

The status lines come as text, `section_statuses`, rendered by
`SectionStatusHelper#section_status`, so the page holds no copy of the status
rule either; it only puts each string where it belongs.

A reply is applied only when no newer save is waiting (`saveTimer === null`,
and no save queued behind it), so a reply to an older draft can't flip the page
back while the engineer is still typing. That includes a rating's checkmark:
clicking a rating marks the button at once, but the status line changes only
when the reply that stored the rating arrives, so a failed save never shows a
rating the server doesn't have.

## autoSave and sendSave

Saves go through `CodeGymSaveStatus` so a refused or dropped save is reported
rather than lost, since these are the engineer's answers.

Typing waits 800 ms after the last keystroke (`autoSave`). A rating click, and
a `change` from an answer control (leaving a text box, a design comparison
pick, a Parsons move), save at once (`sendSave`), so the nudge catches up
within one round trip at the moments someone is likely to press Submit next.
The `change` listener only acts on answer controls: the duck's box sits inside
this form, and its `change` would otherwise save a draft.

Saves go through `CodeGymSaveStatus.queue("answers", …, { latest: true })`, so
only one is on the wire at a time. Each save carries every answer, and the
server writes whichever request takes the response lock last, so two
overlapping saves could land out of order and put older answers over newer
ones. Saves asked for while one is in flight collapse into one, sent when the
first reply arrives with the answers as they are then (the body is a function
for that reason, and it returns `null` once the form is inert, which drops the
save). A reply is applied only when nothing is queued behind it
(`CodeGymSaveStatus.queued`). The queue counts toward `pending()` itself, so
pull-to-refresh waits for it.

A 409 with status `stale` means the server refused the answer's encoding (see
`ResponsesController#stale_answer_sections`) and stored nothing, so the page
has to come back before another save can land. Reloading is the whole
recovery: the server re-renders the section in the encoding it now expects.
The navigation would wipe the banner this save just set, so the explanation is
carried to the page that loads. It is `staleReloaded` rather than the
server's sentence, because the server's asks for a refresh that has already
happened by the time anyone reads it.

## Submit and review

Submit goes through `CodeGymRequest.send`. On success it chains
straight into the review, which the user asks for every time anyway. The
review is a real form POST to the URL the server returned, so `#review`'s
redirects and flashes land exactly as they do from the manual button in
`responses/_submission`; a fetch would follow the redirect itself and swallow
the flash. The two stay separate requests in the same order as two clicks:
the submission is saved and confirmed before the review is requested.

## The submit row

The submit row holds the button, the "saves as you type" note, the hidden
`#submit-readiness` live region that says when answers are saving and when
Submit is ready, and the
nudge (`docs/code-notes/app/assets/stylesheets/pages/today.md`). The nudge
takes the row's full width, so it reads as a line under the button. The row
sits outside `#gym-form`: the controller builds the payload from the answer
fields and ratings and sends `submit: "1"` itself, so the form's fields were
never what Submit posted, and the hidden `submit` field went with the move.
The form being inert while a submit runs leaves the button out, so the
controller disables it.

## Refused submission

Submit starts disabled when the server reports a blocker or an addition is
pending. The controller keeps it disabled until the current draft has a
successful acknowledgement. Server validation remains authoritative: if a
submission is no longer ready, `#create` answers with a
422 carrying `submit_blocker`; the page shows that blocker's sentence in the
nudge and moves focus to it once the form is editable again, so a screen
reader hears why nothing happened. Any other failure shows in the save banner
under its own `submit` key, with the server's sentence when it wrote one, and
the form becomes editable again. The next successful save of the answers, or a
refusal the nudge explains, clears it, so a failure that has since been
overtaken does not sit beside the nudge. There is no `alert()`: a blocking dialog
stops the page and is announced less reliably than the banner's live region.
If the submission was stored but the review could not start, the page carries
`review_start_failed` to the reload, where the submitted state offers the
review button.

A 409 on submit is the same refusal the autosave handles, on the path that
matters more: nothing was submitted, so reloading is what lets the next press
reach the server. The form stays inert behind the reload, because restoring
it would queue an autosave of the payload just refused. This path sets no
banner of its own, so the carried sentence is the only thing that tells the
reader why the page changed.

## pageshow reload

This is the second half of the guard that `DashboardController`'s `no-store`
header starts. The header stops the browser replaying this response on Back,
but Safari keeps a `no-store` page in its back-forward cache anyway and would
restore this form, still editable, for a day that is submitted and reviewed by
then. The app meets this on every iOS home-screen launch. The page reloads
rather than resetting the button the way the loading-form script does on the
review form: there only the button went stale, while here the whole form has.
Answers are autosaved, so the reload loses nothing. The `.today-day` root binds
it as a Stimulus global action, `pageshow@window->answer-form#pageShow`, so
Stimulus adds and removes the window listener with the controller.

## Daily recall

The editable branch renders a hidden recall shell before the exercise
form. The separate offer request can finish after the practice form is
already usable. A submitted dashboard omits the shell.

## Failed generation beside an overrun set

When today's generation failed and the page shows an overrun set (dated
before today), the failure banner carries a "Try again" button posting to
`POST /generate`, which works because no set is dated today. The view asks
`exercise.dated_before_today?`; the banner copy says "today's set" there instead of "a
new set". A failure beside today's own set keeps the regenerate row's button.
