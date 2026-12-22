# Architecture decision quality (CG-07.5)

An Architecture section offers two or three options and asks for a decision
with its reasons. Grading already treats every option as defensible: "There
is no single correct option, so a different defensible choice with sound
reasoning is not a miss", and `miss_reason` forbids "it didn't pick option
X". That rule only holds when every option meets the limits the scenario says
must hold.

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
the same change that fixed the sample section. Review narrowed it the same
day (see "Why the rule was narrowed" below).

- **Generation.** `Architecture.generation_guidance` adds a line right after
  "Present 2-3 viable options", in both modes: no option breaks a limit or
  guarantee the scenario says must hold, and the options differ in how well
  each does against the stated constraints and in their consequences, such
  as cost, latency, operational load or how they fail.
- **Judging.** `Architecture::OPTIONS_JUDGE_LINE` tells the section judge to
  reject as `reasoning_failure` when an offered option plainly cannot meet a
  limit or guarantee the scenario says must hold, since the scenario then
  decides the choice. It also says never to reject an option for meeting one
  at a cost, or for faring badly against a stated fact that sets no limit,
  such as today's latency or the team's size, because weighing those is the
  intended tradeoff. `.judge_guidance` returns the line for an Independent
  section, and `.guided_judge_guidance` puts it in front of the shared Guided
  line and edit line.
- **One authority.** Both lines read `Architecture::MUST_HOLD` ("a limit or
  guarantee the scenario says must hold"), so the two sides name the same
  gate. A spec checks that the generation guidance in both modes and both
  judge guidances contain it.

The generation line says "how well each does against" rather than "how they
fare against". The Guided generation guidance is pinned not to contain
"fare against", the wording the Guided steps used before 2026-12-14, when
steps that asked how each option fared against one constraint added up to
the whole decision.

## Why the rule was narrowed

The first version asked that every option meet "every requirement and
constraint the scenario states". In this kind's own prompts a constraint is
also a plain fact: the generation guidance calls the observable symptom a
constraint, and a scenario may state today's latency, the team's size or a
budget. Under the broad wording a judge could reject a sound exercise
because one option does worse on such a fact, which is exactly the tradeoff
the section exists to teach. `spec/fixtures/judge/architecture_real_tension.json`
is that case: an Independent section, expected `keep_or_edit`, that offers
"Keep sending synchronously inside the request" against a stated 900 ms
p95. A rejection costs a retry and can drop the only planned section.

So the rule now splits what a scenario states into two groups. A limit or
guarantee the scenario says must hold is a gate every option clears. Every
other stated fact is weighed between the options.

## Why the exception was dropped

The first version started both lines with "Unless the question asks whether
a design meets a stated requirement". Nothing else in Architecture supports
that kind of question: the schema asks for a decision plus justification,
the judge task is to choose between the options, and grading says there is
no single correct option. No exercise or fixture used it. The owner dropped
it on 2026-12-22, with its constant and the fixtures' key for it.

## Why reject, not edit

The options are not prose fields (`prose_fields` are title, scenario,
question and teaching note), and the judge may not change the task.
Dropping the limit from the scenario would change the task, so the only
honest verdicts are keep or reject. `reasoning_failure` already covers
wording that gives away the solution, which a forcing limit does, so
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

Grading, `grading_note`, `miss_reason`, answer keys (Architecture still has
none) and the held Guided reference are unchanged. They stay true because
the narrowed rule leaves the other stated constraints in play: grading's
main point, "a decision that addresses the constraints the scenario states",
and `miss_reason`'s "which constraint ... the decision leaves unaddressed"
still describe real work, since every option still does better or worse
against the constraints that set no limit. The Guided step line
(`GUIDED_STEPS_LINE`) is unchanged for the same reason: a step can still ask
what one constraint requires, and the synthesis still weighs the options.

A must-hold limit is the one case those words fit less well, since every
offered option meets it by rule. Addressing such a limit now means saying
how the chosen option meets it and what meeting it costs; a step about it
establishes the gate rather than eliminating an offered option. The fake
provider's Guided section is the all-limits case: both of its constraints
are limits, so its steps establish the two gates, and its synthesis weighs
what each option costs once both are met, such as how soon the receipt goes
out and what the team has to watch. Its teaching note says both options
meet both limits.

If Guided Architecture sections start being rejected as
`reasoning_failure` after this change, the first edit to consider is the
step line's "requires or rules out", towards "requires of any design". That
touches the owner's 2026-12-14 step decision, so it needs the owner first.

## Evidence

`spec/fixtures/judge/architecture_guided_constraint_check.json` holds the old
section, expected `reject` as `reasoning_failure`, and
`architecture_guided_defensible_alternatives.json` holds the corrected one,
expected `keep_or_edit`. Each carries a `decision_check`, a hand-written
label of the must-hold limits it quotes and what each option meets, breaks
and costs. `spec/script/architecture_decision_fixtures_spec.rb` checks that
each label quotes the scenario and covers every option; it cannot tell
whether an option really meets a limit, since a person wrote that part.

`script/compare_models.rb judge_fixtures` runs every judge fixture through
each judge candidate. It makes billed calls, and the owner chose on
2026-12-22 to merge without running it. So whether the line moves a real
judge from keep to reject on the constraint-check fixture, while keeping
the defensible one, is not measured. A future run should also read
`architecture_real_tension.json`, the existing probe for a false reject: it
should stay `keep_or_edit` under the new line.
