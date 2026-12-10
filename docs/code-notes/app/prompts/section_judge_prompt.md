# `SectionJudgePrompt`

The prompt for the judge that checks one generated section before an engineer sees it, moved out of `AiService` (#431). `AiService#judge_section` still makes the call, under the generation deadline, and parses the verdict through `JudgeVerdict.parse`. `CallProfiles::JUDGE_MAX_TOKENS` holds its token cap, as a call setting.

## `.visible` and `.generate`

`.visible` strips every answer-key field, every `ProblemSetIngest::SERVER_STAMPS` field and the kind's `.judge_hidden_fields`, so the judge sees one section as the engineer will, with no concept history. It is public because the blind-solve triage script (`script/key_triage.rb`) builds its solve prompt from the same step, so the rule for what a pre-submission AI call may see lives in one place. After the JSON, `.generate` prints the kind's `.judge_attachment`, when it has one: a multi-file code review's files, every line numbered (#630). It returns the kind's verdict schema as `response_schema:`.

## Difficulty definition

The level meaning comes from `kind.difficulty_definition(rung:, section:)`,
the same value grading and walkthroughs use. The supplied rung remains the
captured configured target; the kind resolves any effective-rung exception.
The definition reads visible section context, never an answer key.

A kind with its own judge (`kind.judge_variant(section)`, today only
Authentic PR Review's `PrReview::Judgment`) gets its request from the
prompt class `VariantPrompts.for` names (`PrReviewPrompt.judge`), with the
same rung as `rung:`, so its system prompt can name the level it reviews at. That judge gets the
level's name only, never `PrReview::RUNG_GUIDANCE`, so its mid-level prompt
stays byte for byte what it was; #851 holds whether it should. The rung comes from
this call, never from the section's `pitched_at`, which the judge never
reads.

## `PRINCIPLE_GUIDANCE`

Fetched by name in `JudgeVerdict::PRINCIPLES`' order, so a new principle fails
loudly here instead of reaching the judge without guidance.

## `.guidance_block`

Stands in for the blank line above the section, so a kind with no judge
guidance renders its usual prompt.
