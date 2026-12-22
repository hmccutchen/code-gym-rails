# What the plan did, on the row

No current plan writes `coverage` or `coverage_reason`: #862 removed
the coverage exception, and those keys survive only on historical rows.

`daily_exercises.plan_notes` (jsonb,
default `{}`, null false) records `{"size" => count, "size_reason" =>
"setting" | "completion" | "gate" | "brake"}` and `{"daily_kinds" =>
[key, key]}` (the pair the plan used, `docs/decisions/daily-kinds.md`) on
every plan, and
`{"coverage" => kind_key, "coverage_reason" => "gap" | "due_check"}`,
`{"shared_concept" => concept}` and `{"brake" => true}` (the gate's persistent
safety hold blocks coverage during recovery or after an isolated skip;
the most recent transition reason alone cannot say so), each only when
it applied
(`DailyPlan::Result#notes`). `brake` has no backfill: a set planned before
it was recorded reads as unbraked, so the swap picker can show its weeks
figure on that day until the row is replaced. The size is the planned count before any
coverage addition, so a coverage day never reads as a larger planned size;
`DailyExercise#planned_size` reads it and `.planned_size_before(date)` finds
the latest earlier one. It is server-owned and written with the row
from the plan that produced it, never recomputed while rendering:
`#generate_judged_exercise` hands it back on `AiService::JudgedSet#plan_notes`.
`RegenerateExerciseJob` rewrites it from the new plan, clearing it when the
new plan recorded nothing, and carry-forward moves it with the row because
it is on the row. No backfill: no earlier plan added a section or shared a
concept, and a row from before sizes were recorded has no `size`, which
the transition log and the dashboard's size lines read as nothing to
compare against.

New generated and regenerated sets also record `kind_rungs`, the all-kind
effective-rung map captured by `ExerciseDraft` from the same difficulty input
used by ingest. Retries reuse it, and `JudgedGeneration` passes it through
`Result#notes(kind_rungs:)`; provider output cannot set it. Held rows retain
their old map. The plan does not query difficulty or suggestion state.
The workload reader validates registry keys and rungs. Absent legacy maps
fall back to observed section rungs; old setting changes while a kind was
absent cannot be inferred. No current setting relabels delivered work.

`reminders` is not the plan's either. A new daily set that was offered open
learner reminders records `{"offered" => 3, "used" => {"term" => 1}}`, counts
only, written by `PracticeGeneration#commit_new` with the row
(`learner-notes.md`). The key is absent when nothing was offered, and a
regeneration, which is offered none, leaves the set without it.

One more key is not the plan's: `learner_extraction`, the set's learner notes
ledger (`LearnerExtraction`, `docs/decisions/learner-notes.md`). It holds
text-free counts of the extraction and reply attempts and the time the set
closed to extraction. It is written after generation, under the exercise
row lock, merging only that key, so the plan's notes are never rewritten
by it; a regeneration replaces `plan_notes` and so starts it fresh, and
Start over drops it.
