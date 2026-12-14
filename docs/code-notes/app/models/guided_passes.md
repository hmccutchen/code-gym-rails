# app/models/guided_passes.rb

`GuidedPasses.for(user)` counts, for each offered kind with support variants, the
learner's newest reviewed Guided sections in a row that got a passing grade.
It stops at `ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT`
(3), the run that moves a junior's Automatic default from Guided to
Independent. The owner chose this on 2026-12-11 (CG-01.12, Q5), CG-01.14
kept the same rule for Debugging, and CG-03.3 slice D for Pattern and
Architecture. Each kind counts only its own sections.

- **Passing.** A passing grade is an AI rating in
  `DailyResponse::AI_RATING_FAVORABLE`, the list
  `DailyResponse#ai_rating_favorable?` reads. The learner's self-rating does
  not count, since a Guided section is not level evidence and no
  calibration rule applies to it.
- **What counts.** Only submitted responses whose section was stamped
  `support_mode: "guided"` and has a review object. A review with no
  rating, such as a walkthrough of a skipped section, is reviewed but not
  passing, so it breaks the run. Independent sections are left out, so they
  neither extend nor break it.
- **Captured, not queried by the plan.** `PracticeGeneration.capture` stores
  the counts as `guided_passes` under the user lock, as it does
  `kind_rungs`. `DailyPlan.for` copies them to `Result#guided_passes`, and
  `DailyPlan::SupportMode` stays pure. It reads no track, level suggestion
  or `KindDifficulty` state, and Guided work still feeds no mastery,
  `RungLedger` or level suggestion.
