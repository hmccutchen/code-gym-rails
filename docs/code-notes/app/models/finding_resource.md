# FindingResource

`FindingResource.for(criterion:, bucket:, language:, written:, shown:)`
picks the one Learn page a finding links to, or nothing. It takes plain
values: the source's criterion and bucket, the learner's language, the
`[concept, bucket]` pairs the learner has written up, and the pairs the
review's short versions already show. The full decision is in
`docs/decisions/targeted-teaching.md`.

## The table

`CANDIDATES` has one row per `FindingCriterion` id, and each row is an
ordered list of candidates. The first candidate that is available and not
already shown wins. Specs fail when a criterion has no row, when a row names
a lesson section, concept or recognition group that doesn't exist, and when
a row lists a candidate that no combination of bucket, language, written and
shown pairs can pick. A lesson section is always available, so a row ends at
its first lesson.

| Criterion | Candidates, in order |
| --- | --- |
| `per_parent_association_query` | concept `n_plus_one`; lesson Reading unfamiliar code, "Read in passes" |
| `committing_partial_writes` | concept `transaction_safety`; lesson Reading unfamiliar code, "Read in passes" |
| `unrequested_behavior_change` | lesson Reading unfamiliar code, "Read in passes" |
| `mutating_caller_input` | concept `array_mutation_pitfalls`; concept `spotting_unstated_assumptions`; recognition `silent_correctness` |
| `requirement_without_owner`, `storage_misses_stated_need` | lesson Designing from requirements, "Questions to ask yourself" |
| `unconnected_parts`, `undefined_boundary`, `unhandled_stated_failure` | lesson Designing from requirements, "The mental model" |
| `shared_state_without_owner`, `operating_limit_ignored` | lesson Designing from requirements, "Common mistakes" |
| `boundary_not_tested`, `repeat_not_ruled_out`, `simultaneous_miss_ignored`, `waiting_not_traced`, `limit_not_measured`, `input_not_inspected` | lesson Debugging from symptoms, "The mental model" |
| `config_source_unchecked` | lesson Debugging from symptoms, "Common mistakes" |
| `dependency_not_isolated` | lesson Debugging from symptoms, "Questions to ask yourself" |

## What counts as available

- A lesson section is available while `LearnLessons.section?` finds its
  heading in that lesson.
- A concept page is available when the source's bucket is in
  `ConceptBucket.slice_for(language)`, that bucket's vocabulary holds the
  concept, and `written` holds the pair. A concept page always uses the
  source's own bucket. `spec/requests/finding_resource_links_spec.rb` opens
  every link the table picks, so this check and `LearnScope` can't drift
  apart unnoticed.
- A recognition guide is available when its bucket is served and Learn's
  grouping draws its block: `.learn_block` walks `ConceptGroup.grouped` over
  the bucket's vocabulary and keeps the group `RecognitionGuide.key_for`
  maps to the candidate's key. The resource carries that group, and the link
  goes to its anchor on the Learn index. No `RecognitionGuide` row is read,
  so the link works before a guide is written.

## What counts as already shown

`shown` holds every `[concept, bucket]` pair a short version renders on the
same review, over all its sections, from `ReviewHelper#review_short_version`.
A concept candidate in it is skipped, so the finding never repeats a page
the review already opened. The attempt page and Progress show no short
version, so they pass an empty list.

`FindingPracticesHelper#finding_resource_line` builds both lists: the
written pairs come from one read of the learner's `ConceptReference` rows
per page.
