# app/models/exercise_section/debugging.rb

`ExerciseSection::Debugging` is the "Symptom-first debugging" kind from
CG-01. It is a new kind, separate from Code Review's Bug Hunt mode, with its
own bucket (`debugging`, vocabulary `ConceptVocabulary::DEBUGGING_CONCEPTS`)
and its own history. CG-01.11 registers it dormant, as
[System Design and Debugging](../../../../decisions/system-design-and-debugging.md)
explains.

- **Answers.** The open stage's draft is the one answer string for the
  section, as for every kind. A Guided answer is `parts:` JSON, read through
  `StructuredAnswer::Kind`.
- **Frozen stages.** Stage answers frozen before the next stage's evidence
  appears live in `daily_responses.debugging_stages`, read by
  `DebuggingStages`. CG-01.13 adds the writer.
- **Hidden evidence.** Later stages and the causes go under `answer_key`, so
  `ExerciseSection.all_answer_key_fields` already strips them and stays at
  two entries.
- **Variants and evidence** are as for System Design: Guided and Independent
  variants that nothing offers yet, and a guided section is not mastery
  evidence.

CG-01.13 removes `extend ExerciseSection::Dormant` once the artifact, judge and
grading exist; CG-01.14 makes it selectable.
