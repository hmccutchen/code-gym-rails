# Daily recall Stimulus controller

The dashboard can render and accept practice before recall arrives. The
controller waits for draft bootstrap before requesting recall. It checks
for early edits or current practice again before displaying the result.
A selected difficulty rating also counts as practice already started, including
a rating-only local draft restored while its autosave is still pending.
The first pointer press, focus, input or change inside the answer form
starts practice: the controller marks practice started and sends the one
skip at once. A press hides the card only on the click, `pointercancel`
or `contextmenu` that ends it, because hiding on `pointerdown` collapsed
the card while the finger was down and the release landed on whatever
had moved under it. Focus, input and change hide it straight away, since
the control already has focus. Either way the controller measures the
touched control before and after hiding and scrolls by the difference,
so it stays where it was. Chrome's scroll anchoring covers some of
this, but not every browser anchors, so the system spec turns it off.
Nothing can be scrolled back at the top of the page; there the control acts first and moves up after. If an offer
arrives after practice begins, the controller attempts to skip it.

Keep recall requests separate from practice saves and use the shared
request module. The server grades the choice and releases any explanation.
The controller inserts returned text as text, moves focus to feedback
when it arrives and suppresses late feedback after practice begins.
