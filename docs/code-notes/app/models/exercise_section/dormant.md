# app/models/exercise_section/dormant.rb

`ExerciseSection::Dormant` marks a kind that is registered but not offered.
Registering first means a stored section of the kind never meets a reader
that raises, and a rollback to this code can still render sets a later
release wrote. The check to run before such a rollback is in
`.claude/rules/deployment.md`.

What dormant means:

- `.planning_host?` is false on every day, so the kind never counts as a
  host for a main-track concept. Only planned kinds reach that hook
  (`DailyPlan.main_track`, `PracticeSchedule::SingleSlot#priority` and
  `DayHosts#can_tag?`), so this changes nothing live; it keeps
  `day_hosts_spec`'s rule, that a kind hiding its concept hosts no
  main-track bucket, true over `ExerciseSection.all`. CG-01.14 has to decide
  how a plan hosts the concept Debugging hides before it offers the kind.
- `.offered?` is false, so `ExerciseSection.offered` leaves the kind out.
  Every place that lets a learner or the planner choose a kind reads
  `.offered`: the Add picker and `ExerciseAddition`'s kind check, Setup's
  level, lock and pair checks (`SectionKindSettings`, `DailyKinds`), the
  swap sheet, the exercise mix ladders, `KindDifficulty#rungs` (and so the
  captured `kind_rungs` and track changes), `ConceptHosts` and the
  planner's reinforcement hosts. The kind is in no layout slot either.
- Until CG-01.13 the hooks that plan, draft, judge or grade raised
  `DormantKindError`. Debugging now defines them all, so the error is gone:
  a Debugging section reaches generation only when a caller names the kind
  itself (a spec, or `GenerationPrompt` with an explicit `kind_rungs`), and
  reaches the page only from a stored set whose manifest lists it.

A kind stops being dormant when its class drops `extend ExerciseSection::Dormant`.
