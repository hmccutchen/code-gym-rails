# app/jobs/regenerate_exercise_job.rb

## `#regenerate`

The job finds its set by the id the controller enqueued it with, never by
today's date. A regeneration claimed just before midnight can run after it,
when the set is a running account's overrun set and no set is dated today;
a date lookup then found nothing, never released the claim, and the
dashboard showed "generating" until the claim went stale (#896). Found by
id, the job finishes the replacement on the set it claimed, and the commit
still checks that set's date against the date it captured. A set carried
forward mid-call has its claim cleared, so the job discards its draft.

`PracticeGeneration` checks mode/settings and the original token under
user, exercise and response locks before anything is written. A
superseded or blocked set writes nothing, so the transaction ends without a
rollback.

## `#release`, `#release_after_failure` and `#record_provider_failure`

`#release` takes the user row lock, releases the exercise's claim with this
job's token, and runs its block only when that release took effect.
`#release_after_failure` logs the error first; the rescue paths use it, and
`#keep_reviewed_set` calls `#release` directly, so a "set was kept" message
is recorded only while the claim is still this job's own. A claim
that went stale and was retaken belongs to a newer attempt, which writes
the outcome, so this job then records nothing and clears nothing. The lock
order is user, then exercise, and the lock reloads the account.

The superseded path releases the claim without the user lock. It records
no message, and the token-checked release is a single atomic update, so it
needs none.

A regeneration captures the participating model targets and credential
identities before the call. It records a provider or setup failure inside
the lock if the captured provider state is current. Changes to the captured
targets, key removal and rotation can supersede an in-flight failure. A
successful response clears a hold while that state is current. The
quality-check notice still explains why the set was kept when a key change
leaves another provider in use and no newer outcome. It leaves today's
newer failure or message intact. Review-blocked notices describe the set's
outcome independently.

## `#generate`

Every regeneration is judged, as first generation is; a weekend one makes a
`bug_hunt`, which never ships unjudged. It runs under the deadline measured from the claim,
so a slow queue pickup comes out of the same budget instead of extending how
long the claim must stay fresh.

## `KEPT_SET_MESSAGES`

A review still running can fail, so the `reviewing` case has its own message
rather than claiming that a review landed.

## `#keep_superseded_set`

It records no error banner: the dashboard's set is intact. The caller
releases only its original token; a retaken claim is untouched. Supersession
can also mean a relevant setting changed during generation.
That settings check applies to inactive users too, so it can discard an
already-billed draft. The old content, draft response, notes and
`regenerated_at` remain unchanged. No automatic paid retry or cadence turn
follows.
