# Capability families

The Add sheet, Setup's exercise mix and the Progress page group their choices
under five capability families: Code Review, System Design, Engineering
Judgment, Implementation and Debugging. A learner looking for practice in a
skill finds it under that skill's heading, where a flat list of a dozen kind
names gave no such cue.

A capability family is a heading on a page. It is a different idea from the
prompt family in `.claude/rules/patterns.md` ("one class per prompt family"),
which is a group of prompts that share wording. The two share no code, and
this doc uses "capability family" for the menu grouping throughout.

## Display only

Nothing stores a capability family, posts one or reads one when planning,
generating or grading a day. Regrouping a kind changes no history, no
preference and no prompt. Each kind and variant answers `family` itself, as it
answers every other per-kind question, and `ExerciseSection.family` raises for
a kind that names none, so a new kind must pick one.
`ExerciseSection::Families` holds the list in menu order, `.group`, which
files items under it, and `.for_bucket`, which names the families whose
offered kinds record into a concept bucket. `ConceptBucket`, which planning
and mastery read, answers only whether a kind records into a bucket
(`.records_into?`) and names no family. A spec in `families_spec.rb` fails
when a model, service, job, prompt or client other than the section registry
reads a family. Its code note is
`docs/code-notes/app/models/exercise_section/families.md`.

## Mapping

| Family | Kinds |
| --- | --- |
| Code Review | `code_review` (with its types and `pr_review`), `security_review` |
| System Design | `ambiguity_hunt`, `architecture`, `pattern`, `system_design` |
| Engineering Judgment | `design_comparison`, `plan_review` |
| Implementation | `challenge`, `parsons_problem`, `pseudocode_to_code` |
| Debugging | `debugging`, `bug_hunt` (a Code Review variant) |

The owner approved the mapping on 2026-12-11. Three calls a reader may
question:

- **`ambiguity_hunt`, `architecture` and `pattern` sit under System Design.**
  The roadmap inventory lists them there. Each asks the learner to reason
  about the shape of a solution before or without writing it.
- **Bug Hunt sits under Debugging and goes last.** In the generation pipeline
  Bug Hunt is a Code Review mode, but the learner's task is to find why
  working-looking code misbehaves. It is the one variant whose family differs
  from its kind's. On the Add sheet, a choice whose family differs from its
  kind's comes last in its family, so Bug Hunt follows Symptom-first debugging
  and its two modes.
- **Code Review has no Progress heading.** Progress groups concept buckets by
  the families of the kinds that record into them, and Code Review's kinds
  record into the shared language buckets. Code Review owns no bucket of its
  own, so a heading for it would be empty.

## Layouts

- **Add.** One fieldset per family in menu order, each under a visible legend.
  The server renders a family hidden when none of its choices is available,
  and the Add controller hides a family once a poll leaves it no option
  showing. The reply's `available_choices` still decides which options show.
- **Setup.** "Your regular sections" stays on top. The other kinds sit below
  it, grouped by family, each family under its legend.
- **Progress.** The language buckets that several families feed come first,
  each with a "Comes up in ..." line naming those families. After them comes
  one section per family with its own buckets, under the family's h2. A bucket
  with several groups is headed at h3; a single-group bucket shows as one
  disclosure under the bucket's name, so today the page has no h3.
  Within a bucket, concepts group as Learn groups them.
