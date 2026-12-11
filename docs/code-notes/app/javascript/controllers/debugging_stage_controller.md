# app/javascript/controllers/debugging_stage_controller.js

The `debugging-stage` controller sends the freeze through
`CodeGymSaveStatus.queue` on the `answers` line, so an autosave already
waiting lands first and none runs during the freeze. The answer field is
read-only until the reply arrives, so nothing typed in between is cleared.

The send is `quiet`, so a refused reveal never enters the save status's
failures. A refusal such as a blank answer shows only beside the button;
held as a failure, it would count as an unsaved change and stop Submit from
starting the review.

The server renders both the stage just frozen, with the answer it stored,
and the next stage; the controller builds no markup and only places that
HTML. After a reveal it sets the field's `data-stage`, which the answer form
sends with every autosave, and fills the field with the reply's `draft`: the
open stage's draft the server holds. That is empty after this tab's own
reveal, and another tab's saved draft when that tab locked the stage in
first. The controller then fires `input`, so the form saves that same text
and confirms the new draft token. Nothing in the reveal path changes the
stored draft, so a second tab never empties the first tab's next-stage work.

A 409 means the tab is behind. The controller raises the same stale-page
event the answer form uses. When the stale-set banner does not take it,
because the switch is off or nothing is unsaved, it carries the answer
form's "set changed" sentence and reloads once other saves land, so the
page comes back on the stage the server holds.
