# PracticeGeneration::Shared

## Why a module and not a parent class

`PracticeGeneration::Addition` used to subclass `PracticeGeneration`, which
gave it `.commit_new`, `.commit_replacement` and their instance methods.
Nothing called them through the subclass, but nothing stopped a caller
either, and an append run carries a context that those commits would
misread. Both classes now include this module instead, so the append class
exposes only `.capture`, `.eligible?` and `#commit` (#864).
`spec/services/practice_generation/addition_interface_spec.rb` holds that
shape.

The module carries no locking. Each commit still takes its own locks in the
order the callers document, and calls `#current?` and `#record_judge_solves`
inside them.

## Context shape

`Shared#current?` reads these `@context` keys: `:user_id`, `:settings`,
`:active`, `:latest_id`, `:predecessor` and `:provider_state`. Only `PracticeGeneration.capture`
writes them, which is why `Addition.capture` builds on it and does not make
its own context. The guard compares the current provider state with the captured state,
including participating model targets in explicit mode, and checks the
credentials bound to the judged result. Identities contain no raw keys.

`Shared` also names `PracticeGeneration::Outcome` and
`PracticeGeneration::SETTINGS`, which stay on `PracticeGeneration`. Both
classes share one namespace, so moving them would only add a lookup.

## `#record_judge_solves`

New, replacement and append commits call it inside the transaction that
writes the set, after the row is written, so the records and the set land
together. A replacement calls it under `with_response_locked` after
`update!`, so a superseded or blocked run writes nothing, and the new records
carry the new `generated_at` as their `set_generated_at`, next to the
replaced set's.

A bookkeeping failure must never cost the engineer their set. The records go
in a savepoint (`requires_new: true`), so a `JudgeSolve::RecordError` rolls
back only the records. The warning names the user, the exercise and the
error's message, which `JudgeSolve.record!` limits to constraint and
attribute names, never row values.

Each solve records the drafting model for its own attempt. A solve without
an observed model falls back to the configured drafting model
(`AiService#model_for("generate_exercise")`). A set with no solves records nothing.

This method lived in `RecordsJudgeSolves`, a concern under
`app/jobs/concerns`, while both generation jobs called it. Once
`PracticeGeneration` became its only caller, a service including a job
concern made jobs and services depend on each other, which archspec's
`no_cycles` check refuses, so the method moved here (#751).
