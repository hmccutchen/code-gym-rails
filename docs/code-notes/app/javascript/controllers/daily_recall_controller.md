# Daily recall Stimulus controller

The dashboard can render and accept practice before recall arrives. The
controller waits for draft bootstrap before requesting recall. It checks
for early edits or current practice again before displaying the result.
A selected difficulty rating also counts as practice already started, including
a rating-only local draft restored while its autosave is still pending.
The first pointer press, focus, input or change inside the answer form
starts practice: the controller marks practice started and sends the one
skip at once. A press only sets the card's `visibility` to `hidden`, so
it keeps its space while the finger is down. Collapsing it on
`pointerdown` moved the control before the release, and the click landed
on whatever had moved under the finger. The card collapses on the
`click`, `pointercancel` or `contextmenu` that ends the press, heard on
the document in the capture phase, so it collapses at the start of the
click and before the control's own handlers. Focus, input and change
collapse it straight away, since the control already has focus. Each
collapse measures the answer form's root, the in-flow block below the
card, before and after and scrolls by the difference. Measuring the
pressed control instead went wrong for a sticky or detached one.
Chrome's scroll anchoring covers some of this, but not every browser
anchors, so most system specs turn it off and one leaves it on. At the
top of the page nothing can be scrolled back, so the control acts and
then moves up. A press that ends in none of the three events, such as
one on the disabled Submit button, which gets no click, leaves the
invisible card's space until the next click anywhere; the owner accepted
that rather than more settle events. Once practice has started,
`complete()` leaves the card's error line alone, since hiding it during
a press would shrink the card under the finger. The skip guard lives
only in `complete()`; `beginPractice()` and `dismiss()` call it as is.
If an offer arrives after practice begins, the controller attempts to
skip it.

Keep recall requests separate from practice saves and use the shared
request module. The server grades the choice and releases any explanation.
The controller inserts returned text as text, moves focus to feedback
when it arrives and suppresses late feedback after practice begins.
