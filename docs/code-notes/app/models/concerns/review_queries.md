# app/models/concerns/review_queries.rb

`ReviewQueries` holds `DailyResponse`'s review predicates stated in SQL, for
queries that can't load each response. It moved out of `DailyResponse` to
keep that class under its length limit; callers still reach every method
through `DailyResponse`. The constants it reads, `AI_RATING_FIELD` and
`ConceptMastery::AI_RATING_RANK`, stay with the Ruby readers they mirror.

## `.reviewed` and `.section_reviewed_condition`

These state `#reviewed?` and `#section_reviewed?` in SQL, for queries that
can't load each response. `.reviewed` is `ai_review` neither NULL nor one of the JSON values Ruby's
`present?` calls blank (`null`, `{}`, `[]`, `""`, `false`), so it matches
`#reviewed?` for every shape `daily_response_reviewed_parity_spec` lists.
`ResponseReview` only ever writes a Hash. A whitespace-only JSON string is the
one known gap (`present?` rejects it, the SQL accepts it); nothing writes one. `CompetencyGate::Evidence` uses it as a coarse filter only.
`.section_reviewed_condition(section)`
takes an Arel node for the section key and tests
`jsonb_typeof(ai_review -> section) = 'object'`, which is what
`#section_reviewed?`'s `is_a?(Hash)` reads. `JudgeSolve.readable` uses it, and
`judge_solve_spec` compares the two across response states.

## `.with_ai_ratings_only`

Loads the given columns with `ai_review` cut down to each
section's `AI_RATING_FIELD`, the one field `#ai_rating_for` reads. A caller
that reads any other part of the review can't use it: difficulty, prose and
rubric checks come back missing. `#reviewed?` and `#section_reviewed?` still
answer as they would on the stored review, since an object section stays an
object, even when it had no rating. A review or section that isn't an object
passes through as stored, so assessment readers can reject it. The
rows are read-only, so a trimmed review is never saved over the stored one.
`RungLedger.for` uses it (#518), and `daily_response_ai_ratings_only_spec`
compares it with the stored column across those shapes.

## `.rated_in`

A coarse prefilter for `AdaptationHistory.each(graded_in:)`. It keeps a day
when the review gives one of the kinds a rating from
`ConceptMastery::AI_RATING_RANK`, and does not check that the section was
answered, so it keeps every day `#assessed_sections` could count and a few
it would not. `#assessed_sections` still decides each loaded day.
`spec/models/daily_response_rated_in_spec.rb` holds that superset for every
section kind and each malformed review shape (#861).
