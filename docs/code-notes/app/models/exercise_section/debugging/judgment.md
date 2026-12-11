# app/models/exercise_section/debugging/judgment.rb

`ExerciseSection::Debugging::Judgment` is the Debugging judge's boundary. A
reply is a keep with a reason, or a reject naming one defect with its
evidence and reason. Anything else raises `JudgeVerdict::Invalid`.

The six defects are an incoherent causal chain, no plausible alternative, an
unsolvable case, evidence out of order, stage 1 leaking the cause, and an
underdetermined case. Each maps to an existing `JudgeVerdict` principle
(`DEFECTS`): unsolvable and underdetermined to `underdetermined`, the rest
to `reasoning_failure`. That keeps `GenerationPrompt::RetryReasons` working
unchanged, so a retry names a fixed reason and never the judge's words.

The judge never edits: rewriting one stage could break the order of the
evidence, so `.valid_edit?` is false and a fault means a retry.
