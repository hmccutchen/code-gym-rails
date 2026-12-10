# app/models/exercise_section/system_design.rb

`ExerciseSection::SystemDesign` is the "Design from requirements" kind from
CG-01. CG-01.11 registers it before anything writes one, so every reader can
already meet a stored section. Nothing offers it yet: it extends
`ExerciseSection::Dormant`. The full reasoning is in
[System Design and Debugging](../../../../decisions/system-design-and-debugging.md).

- **Bucket.** It records under its own language-independent bucket,
  `system_design`, with the vocabulary `ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS`.
  The bucket stays out of `ConceptBucket::LANGUAGE_INDEPENDENT` while the kind
  is dormant, so Learn, Progress, drills and recall do not list it.
- **Answers.** A plain written answer works as for every other kind. A Guided
  answer is `parts:` JSON, read through `StructuredAnswer::Kind`.
- **Variants.** `system_design_guided` and `system_design_independent`
  (`ExerciseSection::SupportModes`). `addition_variants` and
  `standing_variants` stay empty until CG-01.12 offers them.
- **Evidence.** A guided section counts toward completion and workload but is
  not mastery evidence (`.mastery_evidence?` from `SupportModes`).

CG-01.12 removes `extend ExerciseSection::Dormant` and adds the generation,
judge and grading hooks.
