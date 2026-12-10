# DailyRecallPreparation

`PrepareDailyRecallJob` runs this once a scheduled daily set is saved, and
only while `DYNAMIC_RECALL` is exactly `"1"`. A set the learner starts by
hand queues no job. It follows capture, call and commit.

## Capture

Under the user row lock, in the learner's time zone, it locks the current
exercise. It goes on only when that exercise is the one the job was given,
is dated today and is not being regenerated, when the learner has not
started practice on it (`DailyResponse#practice_started?`), and when the
learner has no recall row for today. Once practice has started, the offer
would withdraw any question, so a question made then would only cost two to
four calls. The one-row-per-date index stays the last guard.
`RecallObjectivePick` then chooses an objective from
`RecallObjectives.for(user)`, `RecallEncounters` and `RecallHistory`.
With no objective the service writes nothing and calls nothing.

Otherwise it creates a `dynamic` row in `running` state. The row carries
the exercise id, draft scope and manifest revision, and `selected_at` is
the claim token. The row goes straight to `running`, since this service
reserves and claims in the same transaction. The capture also keeps today's
sections stripped by `ExerciseSection.section_without_answer_keys`, and the prompts
read them only through `SectionContext.render`.

## Call

With no lock held, it asks for a question and then for a blind solve. The
judge sees only the stem, the choices and today's sections. A rejection
buys one more question and solve. A second rejection, a provider error or a
setup error ends the attempt with no question, and the commit deletes the
row.

Any other exception during the call, such as a bug or a lost database
connection, runs the same commit with no question, so the row is deleted
under the same locks and token check. The exception is then raised again,
so the job still fails loudly. Every failure in the call releases the
reservation, and the static bank can still offer a question that day.

## Commit

Under the user lock again, then the exercise and the recall row, it checks
that the row is still `running` with the same `selected_at`. A row another
caller now holds is left alone. The question becomes `ready` only when the
row still matches the current exercise and date
(`DailyRecall#snapshot_matches?`), the set is not being regenerated, and
the same objective is still in `RecallObjectives.for(user)`. A learner's
objection to the finding removes it from that list.

Any other outcome deletes the row (owner decision C). The row was never
shown, so deleting it lets the static bank offer a question that day.

## A worker that dies during the call

A row left in `running` by a worker process that was killed during the call
gets no rescue and no retry. `DailyRecall::PREPARATION_BUDGET` is the
worst case of the job's calls (`PREPARATION_ATTEMPTS` of each, from
`CallProfiles`), and the job's queue permit lasts that long too.
`DailyRecall::PREPARATION_STALE_AFTER` adds `DailyExercise::WRITE_MARGIN`
for the reserve and the commit around the calls. Both live on the model,
which answers whether a row is abandoned, so the service and the offer read
one window. The offer path deletes a `running` row whose
`selected_at` is older than that window (`DailyRecall#preparation_abandoned?`)
and goes on as if there were none, so the static bank can offer a question.
It reads the row under the same user, exercise and recall row locks the
commit takes, so the age it checks is the committed one. A live job cannot
still be calling past its worst case, and if one were, its commit finds the
row gone and returns `:superseded` without writing.

See the [daily recall decision](../../../decisions/daily-recall.md).
