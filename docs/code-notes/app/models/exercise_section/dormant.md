# app/models/exercise_section/dormant.rb

`ExerciseSection::Dormant` marks a kind that is registered but not offered.
Registering first means a stored section of the kind never meets a reader
that raises, and a rollback to this code can still render sets a later
release wrote. It cannot review a day that holds one, expire a queued Add
request for one, or re-save a stored level or lock for one. The check to run
before such a rollback is in `.claude/rules/deployment.md`.

What dormant means:

- `.offered?` is false, so `ExerciseSection.offered` leaves the kind out.
  Every place that lets a learner or the planner choose a kind reads
  `.offered`: the Add picker and `ExerciseAddition`'s kind check, Setup's
  level, lock and pair checks (`SectionKindSettings`, `DailyKinds`), the
  swap sheet, the exercise mix ladders, `KindDifficulty#rungs` (and so the
  captured `kind_rungs` and track changes), `ConceptHosts` and the
  planner's reinforcement hosts. The kind is in no layout slot either.
- The hooks that plan, draft, judge or grade the kind raise
  `ExerciseSection::DormantKindError`, so a path that should not reach it
  fails loudly instead of sending an empty prompt.
- Readers use the base class's defaults: the section partial, the textarea
  answer, `SectionKindGuide` copy and the locale name.

A kind stops being dormant when its class drops `extend ExerciseSection::Dormant`.
