# Architecture decision quality (CG-07.5)

An Architecture section offers two or three options and asks for a decision
with its reasons. Grading already treats every option as defensible: "There
is no single correct option, so a different defensible choice with sound
reasoning is not a miss", and `miss_reason` forbids "it didn't pick option
X". That rule only holds when every option meets what the scenario states.

## The problem

The fake provider's Guided Architecture section required that every paid
order gets its receipt even when the mail provider is down for an hour, then
offered an in-request send with a 250 ms timeout, which loses receipts. One
stated requirement decided the choice, so the section was a constraint check
dressed as a tradeoff. Nothing at generation or judging caught it:
generation asked for "2-3 viable options" without tying "viable" to the
stated constraints, and the judge had no Architecture guidance at all in
Independent mode.

## The decision

The owner chose on 2026-12-22 to add one rule, stated from both sides, in
the same change that fixed the sample section.

- **Generation.** `Architecture.generation_guidance` adds a line right after
  "Present 2-3 viable options": unless the question asks whether a design
  meets a stated requirement, every option meets every requirement and
  constraint the scenario states, and the options differ only in their
  consequences, such as cost, latency, operational load or how they fail.
  It renders in both modes.
- **Judging.** `Architecture::OPTIONS_JUDGE_LINE` tells the section judge to
  reject as `reasoning_failure` when an offered option breaks a stated
  requirement or constraint, with the same exception. `.judge_guidance`
  returns it for an Independent section, and `.guided_judge_guidance` puts it
  in front of the shared Guided line and edit line.
- **One authority.** Both lines read `DESIGN_CHECK_QUESTION` (the exception)
  and `INTENDED_TRADEOFF` (what a real tradeoff looks like), so the two sides
  cannot drift apart.

## Why reject, not edit

The options are not prose fields (`prose_fields` are title, scenario,
question and teaching note), and the judge may not change the task.
Dropping the requirement from the scenario would change the task, so the
only honest verdicts are keep or reject. `reasoning_failure` already covers
wording that gives away the solution, which a forcing requirement does, so
`JudgeVerdict::PRINCIPLES` stays at four and the retry reads the existing
`RetryReasons` line for that principle.

## Why the rule lives on the kind

"One prompt line per vocabulary group" covers a rule about a concept group
that crosses sections. This rule is about one kind's format, whatever its
concept, so it sits on `ExerciseSection::Architecture` beside the existing
options line, and shared prompt code gains no branch on kind. It stays out
of `RUNG_GUIDANCE`, which would repeat it at every rung, add it to the block
`AiService::MAX_LADDER_GUIDANCE_CHARS` bounds, and carry it into grading's
level meaning.

## What did not change

Grading, `miss_reason`, answer keys (Architecture still has none) and the
held Guided reference are unchanged. The Guided step line still asks what a
constraint "requires or rules out"; once every option meets every
constraint, a step can only rule out designs that are not offered, and any
rewording is a later change.

## Evidence

`spec/fixtures/judge/architecture_guided_constraint_check.json` holds the old
section, expected `reject` as `reasoning_failure`, and
`architecture_guided_defensible_alternatives.json` holds the corrected one,
expected `keep_or_edit`. `script/compare_models.rb judge_fixtures` runs both
through each judge candidate. It makes billed calls and was not run for this
change, so whether the line moves a real judge from keep to reject on the
first fixture is not yet measured.
