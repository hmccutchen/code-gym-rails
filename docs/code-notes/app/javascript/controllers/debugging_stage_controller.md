# app/javascript/controllers/debugging_stage_controller.js

The `debugging-stage` controller sends the freeze through
`CodeGymSaveStatus.queue` on the `answers` line, so an autosave already
waiting lands first and none runs during the freeze. The answer field is
read-only until the reply arrives, so nothing typed in between is cleared.

The server renders the next stage; the controller only places that HTML.
After a reveal it sets the field's `data-stage`, which the answer form sends
with every autosave, and fires `input` so the form saves the empty draft and
confirms the new draft token. A 409 raises the same stale-page event the
answer form uses.
