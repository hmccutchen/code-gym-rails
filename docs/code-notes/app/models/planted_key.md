# `PlantedKey`

The one place the four newer discovery kinds (`code_review`,
`security_review`, `plan_review`, `pseudocode_to_code`) bound the answer key
a provider plants, under `answer_key`
(`docs/stored-answer-keys-spec-2026-10-27.md`).

A kind that plants a key extends `PlantedKey::Kind` and answers its hooks:
`.normalize_planted_key` (its shape), `.quoted_key_texts` (which key text
quotes) and `.key_context_fields` (the shown fields the quotes are checked
against, which the key sheet also shows). `ProblemSetIngest#clean_planted_keys!`
stores the cleaned key, or deletes it, through `.store!`. An
unusable key never drops the section: the key only helps grading, and the
grader falls back to today's behavior for a section without one.

`.read(section)` is the one reader of a stored planted key. A Guided section
of a kind that plants a key, Code Review since CG-03.4 slice B, also stores
its step keys under `answer_key.parts` (`GuidedSteps::Kind#arrange_guided_steps!`),
so `.read` leaves `parts` out and gives nil when nothing else is left. It
returns the stored value untouched otherwise, so a section with no steps
reads exactly as before. `ProblemSetIngest#key_note`, `PlantedKey::Kind#quote_tally`,
`CodeReview::PrReview.valid_key?` (which checks the key's exact size, so a
stray `parts` would break it), PR Review's grading and judgment, and the
key scripts (`key_sample_drafts`, `key_sheet_export`, `key_triage`) read
through it, as does `GuidedSteps::Kind#arrange_guided_steps!` for the key
it keeps. `.read!` is `.read` that raises `KeyError` when no key is left,
for a reader that must fail loudly, as a `fetch` did: `PrReview::Grading.parse`
and `PrReviewPrompt`. Only the ingest cleaning step, each kind's
`.normalize_planted_key`, reads `section[PlantedKey::FIELD]` itself, since
it runs before any steps are arranged, and
`spec/conventions/planted_key_readers_spec.rb` fails on a raw read anywhere
else under `app/`, `lib/` or `script/`. A reader that grades
the steps reads `answer_key.parts` through `GuidedSteps.read` instead.

`MAX_LENGTH` (1,500) bounds one field, and `.too_long?` checks every text
in a cleaned key against it, however nested. A field past it drops the whole
key, never cuts it, since a cut field can lose the part grading needs
(`docs/decisions/stored-answer-keys.md`, "A key past the length limit is
dropped"). `.text` only strips, so the check sees the provider's full text.

`.text` and `.list` are the one rule for trimming and capping provider
text. `.text_within?(value, max)` is `.text` plus a length bound, the one
check `GuidedSteps::Config`, System Design and Debugging use for a bounded
field. Besides the keys, `ExerciseSection.usable_text?` (design comparison's
pieces and key), `AmbiguityHunt.reject_unusable!`'s planted list and
`ExerciseSection.normalize_scaffold` call them (#597), each keeping its own
cap; a scaffold label is still cut at `MAX_SCAFFOLD_LABEL_LENGTH`, unlike a
key field.

## The quote match

`.quote_tally` puts each backticked span of the key's quoting text under one
outcome, tried in this order: `verbatim` when its normalized form is a
substring of the normalized code (through `KeyQuote.normalize`, given the
set's language; `docs/code-notes/app/models/key_quote.md`), `reference`
when `KeyReference.resolves?` finds the name it gives in the code
(`docs/code-notes/app/models/key_reference.md`), `scenario` when it is in
the scenario verbatim, and `unresolved` otherwise. The code comes first, so
a span both hold counts as code. Only an unresolved span makes ingest's
outcome `quote_missing`. The Ruby formatter's Layout cops add spaces the provider
never wrote (`{a: 1}` becomes `{ a: 1 }`, `x+1` becomes `x + 1`), and both
formatters add a trailing comma to the last item of a wrapped list, so a
quote of the provider's own snippet would otherwise miss against the code
as shown. A quote whose normalized form is under `MIN_QUOTE_LENGTH`
characters is left out, since a lone `.` matches anything. `.checkable?` holds that rule and is public, so
`DuckReply.quote_outcome` skips the same short quotes. A backtick
inside a quote, such as a JavaScript template literal, splits it into
fragments; the check is a diagnostic, so that limit is accepted.

## The hidden-key line

`.hidden_key_line` builds the one prompt line every keyed kind gives the
generator: which fields the key must stay out of, what the engineer reads
first, the quote rule for a kind whose key quotes, then `GROUNDING`. The
text before `GROUNDING` is each kind's line as it was before the line was
shared, so the generation snapshots changed only by the appended rules.
`GROUNDING`'s reasons are in `docs/decisions/stored-answer-keys.md`
("A code reference is not a misquote").
