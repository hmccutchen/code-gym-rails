# app/prompts/generation_prompt.rb

## `.system_prompt`

A class method, because the system prompt needs only the language's coach and focus, and the draft and the single-section retry send the same text. `AiService#build_system_prompt` reads those from `LanguagePrompts.for` and calls it.

## `#initialize`

The plan, assessed history, delivered history, difficulty and ladders arrive as whole values, so a new
plan field is read here and nowhere else. No default queries the database:
`DailyPlan.for`, `User#recent_performance`, `User#recent_delivered_content`, `KindDifficulty.for` and
`GenerationLadders.for` own those reads, and `generation_prompt_spec` holds
that constructing, rendering and building the schema issue no SQL and mutate
no input.

Optional `kind_rungs:` and `skill_level:` inputs carry the draft's captured
effective rungs and baseline through initial and retry rendering. Guidance
and the code-review file schema use that map. Direct callers can omit both:
construction derives the map from the supplied difficulty and user baseline,
without querying. Ordinary rendered text is unchanged. This narrowly extends
the prompt interface so a later mutation of the draft's user cannot change
the request while ingest and notes retain the earlier rungs.

Reviewed evidence lists only assessed core answers, even when no concept is
known, and renders core totals/skips only for qualified completion. Bug hunts
are removed at the performance reader, not by prompt branches. Delivered
notes carry repetition context only. Empty assessment history does not mean
this is the engineer's first delivered set.

## `#render`

Renders an already-made decision; nothing here reads the clock or rolls
anything, so a retry renders the same from the same inputs. The kinds are
resolved once per render and handed to the embedded schema, so guidance,
hosting and the schema agree,
and `only` narrows them to the one retried kind. The fixed concept line is
folded onto the drilled-concepts bullet, because an empty interpolation on its
own line would break the prompt snapshots.

The learner's training focus is separate from the language coach's system
prompt. An eligible ordinary draft may use one catalog key as a scenario
theme. Older profile labels are length-bounded and wrapped with
`UserText.tagged` as learner-supplied text. An assignment, finding or
single-section retry suppresses both forms of guidance. See
[Training focus](../../../decisions/training-focus.md).

## `#schema`

Resolves kinds through the same `#kinds_for` as `#render`, so the schema
cannot ask for a section the guidance did not describe.

## `#retention_block`

The annotation is `AiService#annotate_retention_concept`, bound at
construction, because that method is a curated `RealSource` excerpt and cannot
move here without changing exercise content. It returns nil when no section
today can host the concept, and `filter_map` drops it, so a day with no host
renders no block.

## `#established_block`

Unlike `#retention_block`, never forces a selection: the text shapes a section
only if the model picks one of these concepts.

## `#fourth_retention_block` and `#fourth_established_block`

The same shape as the main blocks with different wording, and the fourth
blocks list plain concept names where the main retention block annotates each
with its hosts. Four rules share one syntax here; they are not one rule stated
four times, so each keeps its own method and heredoc.

All three fourth-track methods take the requested kinds and stay empty
through `#fourth_planned?` unless the fourth kind is among them, so a retry
for another kind does not name a section its schema lacks.

## `#annotate_reinforcement`

Shows the tier and `drilled` side by side, so the model can tell the system's
reading apart from the engineer's request.

## `#shared_concept_guidance`

Lists the plan's daily kinds (`DailyPlan::Result#daily_kinds`) and states no count, so a
day without a shared concept renders byte for byte as before. `#render` skips
it on a retry, which asks for one section.

## `#scenario_flavor_guidance`

Uses `ScenarioPools::ALL.fetch`, so an unknown flavor fails here
instead of rendering an empty list.

## `#scaffolded_kinds_clause`

Built from the registry, since a scaffolding kind left out of a written list
had its labels truncated mid-word (issue #164).

## `#generation_guidance_for`

Forwards the code-review mode to every kind. Only `CodeReview` reads it, which
`generation_prompt_spec` pins at every language, mode and rung, so no kind
branch is needed here. `alongside:` is the other kinds requested with this
one, not the day's kinds, so a kind's guidance can leave out a comparison
with a section the request does not hold. A single-section retry passes
none, so a `design_comparison` retry drops its code-review overlap line even
on a day with a code review; `generation_prompt_pair_coverage_spec` pins it.
