# app/javascript/code_gym/save_status.js

## Purpose

The autosaves on the dashboard and /setup report through this module, so a
rejected write tells the engineer instead of vanishing. The page's control
keeps whatever the user set, because snapping a slider back under their hand is
worse than the problem this solves. By default, the banner says the change did
not reach the server; a caller can supply wording for a bookkeeping failure
after the user's change was saved.

One exception belongs to the caller, not this file. A save refused because
another tab got there first comes back carrying the state that is actually
stored, and /setup puts that on screen. Keeping the user's value there would
leave the page showing something the server has refused and will keep
refusing, which is the false display this component exists to stop.

The layout's one-shot time-zone detection deliberately does not report here.
Nothing the user did triggers it, so a banner would name a failure they took no
action to cause, and it runs again on the next page load anyway.

The layout loads this through `javascript_importmap_tags`, so it is a deferred
module that imports `code_gym/request` rather than reaching for a global.
Every page script now imports it. `app/javascript/application.js` still puts
it on `window.CodeGymSaveStatus`, because system specs drive the module through
that name inside `execute_script` and `wait_for_function`, which cannot import
a module, and because the bootstrap
(`app/assets/javascripts/code_gym_bootstrap.js`) publishes the name at parse
time, so the module has to take it over when it loads. Its generic failure
wording is rendered onto `<body>` as a data attribute, since a module cannot
read a translation. The banner markup is `shared/_save_status_banner`, rendered
in `<body>`, so `render()` looks the elements up when it runs and waits for
`DOMContentLoaded` if a carried message arrives before they exist.

## `#save-status-announcer`

The visible banner is toggled with `hidden`, and screen readers often stay
silent about a live region that appears with its text already in it. This copy
is always in the page, so a failed save is always announced, and assertively
(`role="alert"`), since the engineer's work did not reach the server.

## `failures`

Failures are keyed by control rather than held as one flag. /setup saves three
different things to one URL, and without a key a successful time-zone save
would clear a warning the exercise-mix save had just earned, while the
rejected checkbox still looked saved.

## `issued`

Guards against two saves of the same control finishing out of order, where a
slow failure would otherwise overwrite the result of the newer save that
succeeded after it.

## `requests`, `probes`, `pending()`

These count work the page shows but the server has not stored yet: a request on
the wire, or a delayed save a page registered through `watch()`.
Pull-to-refresh waits on `pending()` so a reload cannot drop an edit mid-save.

## `settled()`, `leaveWhenSaved()` and `reloadWhenSaved()`

A page that leaves itself must not leave over a save that has not landed or
that failed. `settled(...ignored)` is the one gate: it polls `pending()` every
200 ms and resolves `true` once nothing is left and no key outside `ignored`
has a failure, or `false` after the wait limit or on such a failure.
`leaveWhenSaved(leave, stranded, ...ignored)` runs `leave` or `stranded` on
its answer, and `reloadWhenSaved(conflict, stranded)` is `leaveWhenSaved`
with a reload. A stranded leave stays armed: every finished save and every
`clear` checks the held leaves on the next task, and runs each one whose
blocking failures have cleared with nothing left pending. So a retried save
that lands lets the page leave as it meant to, and `stranded` only has to
explain the wait and offer a Reload button. When nothing is pending and nothing has failed, `settled`
resolves on the next microtask, so a path behind it leaves as fast as before.

Every automatic way the dashboard leaves goes through the gate:

- the answer form's submit, before it starts the review or reloads after a
  409 (`settled("answers", "submit")`);
- the answer form's autosave reloads, for a 409 that says the set changed
  and for a reply that says another tab submitted
  (`leaveWhenSaved(..., "answers")`);
- the fresh-day check's reload (`fresh_day_controller`), which carries its
  "set was replaced" notice only once the leave runs, under its own key
  (`replaced`), and clears that key itself on the reloaded page;
- the review-in-progress poll (`generating_controller`), which reloads
  through the re-armed leave once the other save lands;
- the level suggestion card's and the exercise mix's conflict reloads
  (`reloadWhenSaved`).

These deliberately don't:

- the answer form's `pageshow` reload of a bfcache-restored page, which only
  fires on a page that already left through the gate;
- pull-to-refresh, which the user asked for; it still waits for pending
  saves in its own cancellable loop, but a failure doesn't stop it, the same
  as a user-clicked Reload button;
- the stranded Reload buttons, which the user clicks;
- the push-reminder and write-up reloads, which run on pages without these
  saves.

A carried notice (`carry`, shown once on the next load) never blocks the
gate. It describes the page that reloaded, not a save on this one, and this
page may have no control that owns its key: the submitted dashboard has no
answer form to clear an `answers` notice, so a review poll held on it would
never reload. `reportCarried` marks its key as carried, and `clean` skips a
carried key. A real failure reported later under the same key unmarks it and
blocks as usual.

The answer form ignores `answers` and `submit` because the submit carries
every answer. The level card and the exercise mix ignore their own conflict
key because the refusal that started the wait reports under it. A save that hangs or fails must never
cost an edit to a forced reload. So after ten seconds, or while any key but
`conflict` still has a failure in `failures`, it calls `stranded` instead,
which hands the reload to the user and leaves the failed selection on the page
to retry. A failure counts whether it came before the wait or during it, and
stops counting once that key saves or is cleared. The conflict key is left out
because the refusal that started the wait reports under it, and so does any
later save from the same out-of-date page. The level suggestion card and the
exercise mix both use it. Pull-to-refresh keeps its own loop, because it polls
faster, cancels when the pull ends and resets its spinner instead.

## `watchUnsent()`, `unsaved()` and `leaveDiscarding()`

The out-of-date banner (`docs/code-notes/app/javascript/controllers/fresh_day_controller.md`)
needs to know whether a reload would lose anything the person typed.
`unsaved()` is the one statement of that rule: `pending()`, a failure under
any key that was not carried, or a probe registered through `watchUnsent`.
It takes keys to leave out, as `settled` does: the answer form's refused
autosave asks with `answers` left out, since that refusal is the conflict
being handled, not something else a reload would lose.

Those probes are kept apart from `watch` on purpose. A `watch` probe counts
toward `pending()`, and every gate above waits for `pending()` to clear. Text
typed into the duck box or the explanation box is never saved on its own, so
a probe for it would never clear: the answer form's reloads and the fresh-day
reload would wait out the ten-second limit and strand, and pull-to-refresh
would never reload. An unsent box only matters to the banner, so only
`unsaved()` reads it. The duck and explanation controllers each register one
in `initialize()`, guarded by `isConnected`, since the explanation box
replaces its own element and the old controller's probe stays in the list.

`leaveDiscarding(leave)` is the banner's Reload: `leaveWhenSaved` with every
key that has a failure ignored, and `leave` as the stranded callback too, run
once. So an in-flight save lands first, and nothing that failed, before the
press or during the wait, holds the reload past the wait limit.

## `queue()` and `queued()`

A control whose saves must not overlap queues them under its key. Without
`latest`, every save goes out in order, which Setup's controls need: the
exercise mix's next save carries the version the one before it moved to. With
`latest`, saves asked for while one is in flight collapse into a single save,
which the dashboard needs, since each of its saves carries every answer. A body
given as a function is read when the save is sent, so it carries the state as
it is then; returning `null` drops that save. The next save is sent a task
later, not a microtask, so the reply's own handlers have updated whatever the
next body is built from (the mix's version, again). Waiting saves count toward
`pending()`.

`offline` retries a save that got no reply at all (the fetch rejected), and
shows the given sentence instead of the generic one while it waits. It may be
a function, read on every failed attempt, so a retry already waiting shows
the caller's current wording. Only the
dashboard's answers pass it. It waits for the browser's `online` event or a
timer (`RETRY_DELAYS_MS`, 5 to 30 seconds), whichever comes first, then reads
the body again, so the retry carries the newest answers. The shared queue
leaves HTTP replies to the caller. The answer form schedules its own one
retry for a transient HTTP failure through this same queue. The line stays
busy while it waits, so `pending()` stays true and pull-to-refresh will not
reload over the unsent save. Every attempt goes through `save()`, so the
`issued` ticket check still applies to each one.

A lost connection can also mean the server stored the save and only the reply
was lost. Retrying is safe for answers because `ResponsesController#create`
accepts the same payload twice. It would be wrong for the track proposal's
answer count, which increments on every request, and that is why retrying is
opt-in per queue rather than the default.

`quiet` keeps a queued save's failures out of the banner. The layout's
one-shot time-zone detection is something the user never asked for, so it
should not raise the banner. It still queues, under `time_zone`, so an older
write can't land after a newer one; Setup's time-zone select shares the
`time_zone` key with the detection.

`line` puts a save on another key's queue while its failures still report
under its own key. Setup's track Apply and read-only previews use the
exercise mix's line (`line: "exercise_mix"`). Apply keeps the displayed
confirmation even if a predecessor moved its version; the resulting 409
requires a new preview and another explicit Apply. A mix save waiting behind
the track reads its body after the reply has been applied. `queued(key)` names a
line, so `queued("exercise_mix")` also counts a waiting track save. `latest` collapses only
into a waiting save of the same key, so one control never replaces another's
body.

## `report()` and `clear()`

A failure that is not a save, such as a refused submission, still belongs in
the banner, so callers can report one under its own key.

## `save()`

The optional fifth argument, `failureMessage`, replaces the wording for every
failure: a dropped connection, a refusal and a session redirect. The track
proposal uses it for its separate answer-count request: the choice was saved,
the count could not be updated, and the user need not repeat the choice. Keys,
pending requests and out-of-order replies work the same way with or without
it.

`save` resolves with `{ ok, status, data }`, so a caller able to act on a
particular refusal can. Callers that cannot simply ignore it; the failure has
already been reported either way.

`fetch` follows redirects, so a request made after the session expired arrives
as the login page: status 200 and `ok` true, for a save that stored nothing.
Neither endpoint redirects on success, so a redirect can only mean the write
did not happen.

The request itself goes through `CodeGymRequest.send`, which reads the CSRF
token safely, parses JSON only when it can, and decides what the banner may
say: the server's sentence when the reply is the app's own, the module's one
signed-out sentence after a redirect, and `GENERIC` otherwise. A body function
that throws drops its save rather than stalling the key's queue. A dropped connection's
browser string ("Failed to fetch") is never shown.

## `CARRIED` and `carry()`

A caller that reloads in answer to a refusal navigates before the banner it
just set can be read, so the message has to reach the page that replaces this
one. It goes through sessionStorage rather than a query parameter: the reload
is a plain `window.location.reload()`, and a parameter would survive in the URL
and announce itself again on every later load.

The stored message is bound to the path, because the reloaded page is the only
one meant to read it. A caller that sets a message and then never reloads (a
refused navigation, a closed tab) would otherwise leave it for whatever page
this partial renders on next, which could be days later and about nothing the
reader did.

One message is stored at a time, so a second `carry` before the reload
replaces the first. The dashboard has two callers, the answer form and the
fresh-day check, and
`docs/code-notes/app/javascript/controllers/fresh_day_controller.md` ("Two
notices, one stored slot") says why the answer form's sentence is the one
that survives.

`clear(key)` takes a carried message off the banner like any other. The key
stays marked as carried, which only matters to `clean`, and a later
`report` under that key unmarks it.

Private browsing can refuse the sessionStorage write. The reload still happens,
and the page it lands on says nothing, which is where it started.
