# app/controllers/dashboard_controller.rb

## `#show`

The featured concept is not loaded here: the view reads
`FeaturedConceptHelper#featured_concept`, once per request, so the callout
renders in every state the dashboard shows and each section's marker reads
the same pick. `#status` does not read it, because picking the week's concept
is not generation progress.

`#load_todays_set` finds the set through `User#current_exercise!` with
`carry: true`, so a dashboard load carries a held set forward whatever
`HELD_SET_LOOKUP` says, as it always has. That method re-reads today's set
outside the query cache after the move: a load that lost the race to another
tab's move used to re-read a cached nil and show the paused panel.
`#freshness` reads `User#current_exercise`; `#status` reads `User#todays_exercise`,
unless the page names the set it is waiting on (see "Which set `#status` answers for").

`#load_todays_set` gives the stored response `current_user` as its user, so the review's
short version reads the exposure index the page already built for the
signed-in user instead of loading the user again and building a second one.

For a submitted response with a review, Today preloads its saved findings
and their immediate practice attempts. All reviewed sections share one
attempt lookup, including sections where the learner has yet to start.

When generation is paused, the paused state renders the manual generate
button back in, so the user can still ask for a set.

`opened_at` is also written when generation resumes
(`docs/decisions/pausing-generation.md`, "Resume ends the run"); this action
is the write that means the set was shown.

`#show` calls `DailyExercise#mark_opened!` on the set it is about to render,
after the regenerating check has returned, so a set behind the spinner is
not stamped. The write is one guarded `UPDATE` on a GET, with no read back:
when another request stamped the set first, this copy holds its own time in
memory, a moment later than the stored one, and nothing on the page reads it. It records that the
page was shown, which is the fact the pause rule needs, and `#load_todays_set`
already writes on this action when it carries a held set forward.

## Submitted learner notes

When a submitted day has learner notes enabled, the controller builds the
explain box and shows any previously saved note as read-only text under its
stored question. Before submission the controller skips both reads, so
answering the exercise does not need a learner-note lookup.

## `#freshness`

An open dashboard asks this whether to reload
(`docs/code-notes/app/javascript/controllers/fresh_day_controller.md`). The
page sends the draft scope of the set it shows, empty when it shows none.
Today's set answers for itself: `DailyExercise#freshness_against` returns
`:current`, `:stale` or `:replaced`
(`docs/code-notes/app/models/daily_exercise.md`), and the action only looks
that name up in `FRESHNESS_REPLIES`. A day with no set answers as `:current`.
`fetch` raises on a name the table lacks, so a new outcome on the model
cannot pass through as a silent "fresh".

A day with no set is never stale: a reload then would start on-demand
generation and pull the form away from someone still working on yesterday's
set past midnight. A set behind the regeneration spinner is not stale
either, so the page reloads once, to the finished set.

`replaced` is true when the scope the page sent is an earlier write of
today's own row: the set the person was looking at was regenerated, most
likely from another tab. The reloaded page then says so. A new day's set
stays silent, since nobody expects yesterday's set to still be there. The
`shown` parameter is only ever compared with the signed-in user's own set
for today, so a made-up scope or another account's scope learns nothing: it
gets the same `stale` answer as any other value and is never `replaced`.

## Which set `#status` answers for

While `#show` renders a regenerating set as the generating panel, it hands
that set to `dashboard/_generating`, which polls `GET /dashboard/status?set=<id>`.
`#status` then answers for that set, found among the signed-in user's own sets
(another account's id finds nothing and falls back), whatever its date. A
regeneration claimed at 23:59 and finished at 00:01 used to leave the poll on
`pending`, because no set was dated the new day (#921).

For a named set, `ready` means only that its claim is gone; `#show` decides
what the reload renders, including a failure banner.

With no `set`, `#status` keeps reading today's set. That is the case where
the panel waits for a new day's set, and an overrun set from yesterday must not
answer `ready` for it: `#show` would render the generating panel again and the
page would reload on every poll.

`#status` also treats a regenerating set as not ready and keeps its own line
for it. `#status` answers `pending` for a regenerating set even when today's
generation failed, so sharing one "finished set" reader with `#freshness`
would change which answer wins there.

`FRESHNESS_CHECK_GAP` is the shortest time between two checks from one page,
and `REPLACED_NOTICE_SHOWN_FOR` is how long the replaced notice stays before
a presence signal may take it away. Both are read only by
`dashboard/_fresh_day`, which renders them in milliseconds for the
controller; nothing on the server limits requests by them.

The set that answers is `User#current_exercise`, with the held set included only under `HELD_SET_LOOKUP` (`held:`). A running account's overrun set answers for itself with or without the switch, so a tab on it gets `current` until a newer set exists. With the switch on, a held set whose scope matches the page answers `current`: the page's next real request moves it. With `STALE_SET_BANNER` on, a page that shows a set (a non-empty `shown`) when no set answers gets `FRESHNESS_REPLIES[:out_of_date]`, and every reply but `current` carries `banner:`, the sentence `StaleSetNotice` picks (`CurrentSetLookup#out_of_date_sentence`, shared with every not-current reply). With it off the replies are today's, byte for byte. `@stale_set_banner` tells `dashboard/_fresh_day` whether to render the banner's strings. The rule is the `A held set stays current` entry in `.claude/rules/answers.md`.

Like `#status`, it only reads. It does not call `mark_opened!`, enqueue a
job, or carry a paused user's held set forward; those belong to `#show`,
which the reload runs.

## `#handed_out_over?`

`#load_todays_set` drops an overrun set (one dated before today) only when
the scheduled hand-out is due and the day's missing-set state would start
generation, so `#settle_missing_set` then starts today's set. Before 8am,
or when nothing would start (a failure today, a weekend),
the overrun set stays on the page. An account with no usable key never
gets here: `ApplicationController#require_provider` sends it to the key
screen first, so that screen wins over an overrun set. `#show` asks for the
missing-set state once (`#todays_missing_set_state`), and this check and
`#settle_missing_set` share the answer. The new response for an overrun set
is dated with the set, and the page header shows the set's date. The rule
is the "A running account's set left open past midnight" section of
`docs/decisions/pausing-generation.md`.
`#handed_out_over?` also drops the overrun set when the state is `:generating`,
which a Try again click (`POST /generate`, flash `generating`) produces at any
hour, so the next load shows the generating page and starts no second job.
`DailyExercise#dated_before_today?` is the one date test, shared with
`User#overrun_exercise`.

## `#settle_missing_set`

The plain values come from `CurrentSetLookup#missing_set_state`, which the out-of-date sentence also reads, so the banner and the reload ask `MissingSetState` the same question.

`MissingSetState` decides what a day with no set shows, and its order is the
rule: a missing provider first, then a fresh manual trigger
(the `flash[:generating]` that `DailyExercisesController` sets), today's
failure, the weekend, and the pause. The controller only reads the user and
the clock into plain values, enqueues `GenerateDailyExercisesJob` when the
state is `:start_generation` and shows that as `:generating`. A regenerating
set shows `:generating` too, before any of that runs, so the view reads
`@content_state` for what the content area shows. No request reaches
`:awaiting_provider`: `ApplicationController#require_provider` lets through
only a user who is `provider_ready?`. The view has no branch for it, so a
change that makes it reachable needs one.
