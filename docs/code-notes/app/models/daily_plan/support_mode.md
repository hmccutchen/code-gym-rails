# DailyPlan::SupportMode

`app/models/daily_plan/support_mode.rb` decides whether each planned section
of a kind with support variants (System Design, Debugging since
CG-01.14, and Pattern and Architecture since CG-03.3 slice B, offered since
slice D) is Guided or Independent. It is the one place that decides it.
The full reasoning is in
[System Design and Debugging](../../../../decisions/system-design-and-debugging.md),
"Which mode a section gets".

## The order

0. **A chosen type that can't be guided.** Before anything else, the
   kind's `.guided_format?(plan:)` says whether the format the plan holds
   can be Guided. It runs before `Result#select_delivery_variant` lets a
   kind change the format, so it answers only for a type the learner chose
   in Add or Setup. When it says no, the section is Independent, over an
   Add request, a standing choice and the junior default. A rolled format
   is settled the other way round: the mode is decided first, and the kind
   keeps the roll to a format that has steps. Every kind answers yes by
   default (`ExerciseSection::SupportModes`). Code Review answers no for
   every format until CG-03.4 slice D (`CodeReview::Guided`), so its
   section is always Independent; once offered, it says no to Bug Hunt and
   to a chosen multi-file or PR Review type. CG-03.4 slice A added the step; see
   [Guided Code Review](../../../../decisions/system-design-and-debugging.md#guided-code-review-cg-034).
1. **An Add request.** A Guided or Independent variant chosen in Add
   arrives through `DailyPlan::CodeReviewFormat` as
   `Result#requested_support_modes`, only on a plan that holds its kind.
   A deliberate choice wins for that one exercise.
2. **A target on the section.** When the plan put a retention check, a
   reinforcement entry, a drill or a finding on the section
   (`Result#targets?`), the section is Independent. Guided work is not
   mastery evidence and cannot resolve a finding, so a target on a guided
   section would be spent on work that cannot count for it.
3. **The standing choice** from Setup, read from the captured settings
   (`.standing`, into `Result#standing_support_modes`), as the Code Review
   standing type is. `.standing` takes the whole settings hash. For most
   kinds the choice is a variant in `section_kind_variants`; for a kind
   whose variant slot holds something else (`.support_choice_apart?`, Code
   Review alone, whose slot holds the review type) it is a mode in
   `section_kind_support_modes`, read only when the kind offers it
   (`.support_mode?`). The same two predicates decide what Setup may save
   (`SectionKindSettings`), so the rule is stated once. `.standing` reads a stored variant only when the kind
   offers it in Setup (`.standing_variant`), so a kind whose modes are
   built but not offered (Pattern and Architecture in CG-03.3 slice B, until
   slice D) never takes a stored choice.
4. **The rung's default** from the captured `kind_rungs`: Guided at junior,
   Independent otherwise (`SupportModes#default_support_mode`). A junior
   whose last `GUIDED_PASSES_TO_INDEPENDENT` reviewed Guided sections in a
   row each passed gets Independent. The count comes from the captured
   `guided_passes` (`GuidedPasses`, through `Result#guided_passes`), so this
   module reads nothing. Only this step changes: an Add request, a target
   and a standing choice still win. The rule is the same for every kind
   with support modes; slice D removed the hook that let Pattern and
   Architecture plan Independent at every rung while they were dormant.

`Result#targets?(kind)` is the one list of what the plan aims at a kind,
and `Result#assigned_objective?` is true when it aims at any of its kinds.
It reads the section's own assignment and finding, and the track that
feeds its kind: the fourth track for a fourth kind, the main track for any
other. An entry that names its kind, as the protected tracks' entries do,
targets that kind alone. An entry with no kind targets the plan's kind on
that track, which is right because a plan holds one kind;
`daily_plan_single_exercise_spec` pins that.

## Where it runs

`Result#select_delivery_variant` applies it first, before the early return
for a resolved Code Review type, so a day whose Code Review type was chosen
in Add or Setup still resolves its support modes. It takes `kind_rungs`,
which `ExerciseDraft` captured, so `DailyPlan` reads no `KindDifficulty`.
When nothing changes it returns the same plan, so applying it twice is
harmless. The result is `Result#support_modes`, which `ExerciseDraft` hands
to ingest and to the generation prompt; ingest stamps it on the section as
`support_mode`.
