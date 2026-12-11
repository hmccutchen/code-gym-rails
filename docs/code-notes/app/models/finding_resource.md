# FindingResource

`FindingResource.for(source:, user:, shown_concepts:)` picks the one Learn
page a finding links to, or nothing. The full decision is in
`docs/decisions/targeted-teaching.md`.

## The table

`CANDIDATES` has one row per `FindingCriterion` id, and each row is an
ordered list of candidates. The first candidate that is available and not
already shown wins. A spec fails when a criterion has no row, or when a row
names a lesson section, concept or recognition group that doesn't exist.

| Criterion | Candidates, in order |
| --- | --- |
| `per_parent_association_query` | concept `n_plus_one`; lesson Reading unfamiliar code, "Read in passes" |
| `committing_partial_writes` | concept `transaction_safety`; lesson Reading unfamiliar code, "Read in passes" |
| `unrequested_behavior_change` | lesson Reading unfamiliar code, "Read in passes"; concept `silent_behavior_change`; recognition `plan_review` |
| `mutating_caller_input` | concept `array_mutation_pitfalls`; concept `spotting_unstated_assumptions`; recognition `silent_correctness` |
| `requirement_without_owner`, `storage_misses_stated_need` | lesson Designing from requirements, "Questions to ask yourself"; recognition `system_design` |
| `unconnected_parts`, `undefined_boundary`, `unhandled_stated_failure` | lesson Designing from requirements, "The mental model"; recognition `system_design` |
| `shared_state_without_owner`, `operating_limit_ignored` | lesson Designing from requirements, "Common mistakes"; recognition `system_design` |
| `boundary_not_tested`, `repeat_not_ruled_out`, `simultaneous_miss_ignored`, `waiting_not_traced`, `limit_not_measured`, `input_not_inspected` | lesson Debugging from symptoms, "The mental model"; recognition `debugging` |
| `config_source_unchecked` | lesson Debugging from symptoms, "Common mistakes"; recognition `debugging` |
| `dependency_not_isolated` | lesson Debugging from symptoms, "Questions to ask yourself"; recognition `debugging` |

## What counts as available

- A lesson section is available while `LearnLessons.section?` finds its
  heading in that lesson.
- A concept is available when the source's bucket is in
  `ConceptBucket.slice_for(user.language)` and that bucket's vocabulary holds
  the concept. A concept page always uses the source's own bucket.
- A recognition group is available when `RecognitionGuide::GROUP_KEYS` holds
  it, its bucket is served, and the Learn index draws a block for it. A
  language-independent bucket is its own group and sits on that bucket's
  single `core` block (`#learn_group`); a named group sits in the source's
  language bucket. The link goes to the block's anchor on the Learn index.
  No `RecognitionGuide` row is read, so the link works before a guide is
  written.

## What counts as already shown

`shown_concepts` is the `[concept, bucket]` pair the review's short version
renders for the same section, from `ReviewHelper#review_short_version`. A
concept candidate equal to it is skipped, so the finding never repeats the
page the review already opened. The attempt page and Progress show no short
version, so they pass an empty list.
