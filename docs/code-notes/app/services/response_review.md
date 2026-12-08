# app/services/response_review.rb

The successful merge clears a same-day generation failure only when the
locked owner still has the exact failure and credential the review observed
before dispatch. A late review preserves a newer outcome, even when the
newer message has the same text. The grade can still be saved while its
review claim is current.

Applies a review to a submitted response: takes the review claim, asks the
provider for the sections still missing, stores the results and failures,
records mastery, and reports what happened as an `Outcome`. It knows nothing
about HTTP; `ResponsesController#review` turns each outcome into a redirect
and a message.

## `#reviewer`

Built inside `#call` rather than in the constructor, because `AiService.for`
can raise, and that has to come back as a `:provider_error` outcome like any
other provider failure.

## `#call`

Runs in the user's zone, so "today" means the user's day whoever calls it.

The claim makes a second click back off instead of making a second provider
call. It is released with its own token on every exit that still owns it, an
unexpected error included, so a review that overran its window can't clear
the claim of the one that took over. Two exits leave it: `:set_cleared`, whose
row is gone, and `:busy` after a takeover, where the claim belongs to the
review that took it.

The missing sections are counted again after the row is reloaded under the claim:
another request may have finished the last section between the first check
and the claim.

The user and then response are locked before results are written. Start over and
regeneration refuse while the claim is fresh, but once it goes stale either can
destroy the row during the provider call, which comes back as `:set_cleared`.

## `#store`

Locks a fresh user row, then reloads and re-checks the claim under the
response lock before writing anything. The review label takes the provider
from successful grading results in the current batch. A local-only result
preserves an earlier label. Injected results using the old shape retain the
account-provider fallback. The usage ledger identifies individual calls when
sections were reviewed on different attempts. A review
that overran its window may find another review has taken the claim over. It
then writes neither grades nor mastery, leaves the claim alone and reports
`:busy`, because the review that now holds the claim will grade the same
sections. Without the check both would record mastery for the same answers.

Inside that lock, the writer compares assessed core answers before and after
the successful merge. Only the transition from none to at least one counts
down paused concepts. A supplementary bug hunt, walkthrough-only or invalid
first batch leaves the countdown for a later valid core answer. The actual
pre-merge review keys initialize a response's legacy cutoff. Newly consumed
successes revise enrolled daily contributions through pure transitions;
they never add an accumulated aggregate to already-mutated columns.
The response save, receipt, mastery suffixes and skipped-check attempts stay
in the same transaction. Mastery rows lock in ascending ID order.
Authoritative receipt/suffix validation occurs here, after the provider
call. Pre-existing corruption can reject storage on every retry and incur
further calls until repaired. There is no preflight or zero-billing promise.
The default-on activation, default-off compatibility and legacy-prefix limits
are in `docs/decisions/daily-mastery-reconciliation.md`.

## `#after_review`

A reviewed day can't be regenerated, so an earlier regeneration error would
otherwise ask for a retry that is impossible.

## `#log_diagnostics`

Pairs the AI and self ratings per section, to read beside
`GenerationDiagnostics#difficulty`. Remove it once that question is
settled.

It logs `daily_exercise.date` rather than `response.date`, because the
response's date can fall a day after the generation event it correlates with.

## `#log_pseudocode_diagnostics`

The counterpart to `AiService#log_pseudocode_critique`. It logs counts and
flags only, never pseudocode or critique text.

## `#graded_missed`

The prose judge may have merged the stored missed points, so this reads the
grader's originals under `graded_prose` when they exist.

## `#stored_failure`

Uses the section's own failure time, since the review as a whole waits for its
slowest section.

An eligible submitted answer can request a finding-source citation in the ordinary grading call. A committed target reaches only its own section's grade. After winning the claim, the store transaction records any valid finding effect beside the review and updates the accepted practice under the same owner lock as ordinary mastery. A failed save rolls back both. [Finding-specific practice](../../../decisions/finding-specific-practice.md)
