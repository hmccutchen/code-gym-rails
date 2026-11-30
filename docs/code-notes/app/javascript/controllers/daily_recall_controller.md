# Daily recall Stimulus controller

The dashboard can render and accept practice before recall arrives. The
controller waits for draft bootstrap before requesting recall. It checks
for early edits or current practice again before displaying the result.
A selected difficulty rating also counts as practice already started, including
a rating-only local draft restored while its autosave is still pending.
Interaction with the answer form hides the card immediately. If an offer
arrives after practice begins, the controller attempts to skip it.

Keep recall requests separate from practice saves and use the shared
request module. The server grades the choice and releases any explanation.
The controller inserts returned text as text, moves focus to feedback
when it arrives and suppresses late feedback after practice begins.
