# app/models/problem_set_ingest.rb

## `Suggestion`

`bucket` is the vocabulary bucket the off-list concept would have belonged to. `SuggestedConcept` records the suggestion under that bucket.

## `Unusable`

`concept` is nil when the refused section's tag is off-vocabulary, so a retry is only asked for a concept the plan could have placed. `code` is the `<kind>.<check>` code the kind refused with (`ExerciseSection.refusal_codes`), and the "No usable section left" error carries it too when exactly one section was refused, which is always the case for a one-kind retry. A retry's prompt reads it to say why the section was turned down (#610).

## `.call`

It raises `ProviderError::InvalidResponseError` when the set cannot be used. When every section failed its kind's `.reject_unusable!`, the error is the subclass `ProviderError::UnusableSectionError`, which `JudgedGeneration` counts as a spent retry rather than a failed one. Each `Unusable` entry keeps the refusal's code and, when the refusal names its failed check, its `failure`, and the error raised for a single refused section carries both, so the retry can name the check. A caller that passes no rungs (`pitched_at: nil`) gets no `pitched_at` or `eased` stamps.

## `.prune_to_expected_keys`

This only drops unexpected keys from a draft that has already been ingested. It works on a deep copy, so the draft the logs read stays intact.

## `#reject_missing_sections!`

A set missing an intended section is refused, because a short set would under-report `sections_total` and shrink tomorrow's set. Extra sections are fine.

## `#reject_unusable_sections!`

A refused section is removed on its own. The next shape in its slot then resolves and is checked in turn.

## `#normalize_diagrams!`

A diagram is rendered into an HTML data attribute, so it is held to `MermaidSource`. An unusable diagram is deleted rather than repaired.

## `#normalize_reference_prose!`

A section's `reference` block reaches the page through `glossary_wrap`, which
needs strings. A `reference` that isn't a hash is deleted. Its tagline, explanation and senior lens are deleted when they
aren't strings, and its tradeoffs keep only nonblank strings, or are deleted
when none is left. It reads every section's `reference`, so a kind that adds
one needs no change here.

## `#key_notes`

Runs last, after `ground_code_review!` has stamped the server's own
`current_schema`, so the quote check reads the code as formatted and the
schema as shown. Every winning section whose kind plants a key gets one note, so the
log line count is the denominator the quote threshold needs. A key problem
is a note, not an `Unusable`: `unusable_sections` feeds the "No usable
section left" error and lists dropped sections, and a key problem never drops
a section. A note reads the key through `PlantedKey.read`, so a Guided
Code Review section's step keys under `answer_key.parts` never count as a
planted key or change its outcome.

## `#clean_planted_keys!`

A step of its own, right after `reject_unusable_sections!`, over every keyed
section in the set, including one that lost its slot. `#key_notes` reads
winners only, but `JudgedGeneration` keeps every planned kind
(`prune_to_expected_keys`), so a planned section an unplanned one beat still
ships, and its key has to be clean too. Inside `.reject_unusable!` it would rely on every
overriding kind calling `super`; here no kind can skip it.

A cleaned key with any field past `PlantedKey::MAX_LENGTH` is deleted, and
so is one its kind's `.unusable_key_reason` names a reason for (a multi-file
`code_review` key whose files or evidence don't match the section). The
section stays, and the reason is remembered in `@dropped_keys`, so
`#key_notes` can tell it apart from a key that was never sent: its outcome
is `too_long`, `files_unmatched` or `evidence_unlocated`, not `missing`.

## `ServerStamps`

The steps that write the fields only the server may set, in a module of their
own because the class is near its length limit. `#strip_server_stamps!` drops
every provider copy.

The one value read from the provider is `reminders_used`, and only on the
section that was offered reminders. `#take_reminder_claim!` takes it off as
the first step of `#call`, because PR Review refuses a section carrying a
field it does not know, and an offered section always returns this one, even
empty. With no offer the prompt never asks for the field, so it stays on the
section and PR Review refuses it like any other stray field.

`#stamp_reminders!` is the last stamp, so a term is looked for in the section
as the server finished it, with its own scenario in place of the provider's.
`ReminderOffer#used_in` keeps the references that hold and ignores the rest,
so a bad claim never costs the section. The kept list is a server stamp like
the others. `JudgedGeneration` takes it off before anything is judged.
