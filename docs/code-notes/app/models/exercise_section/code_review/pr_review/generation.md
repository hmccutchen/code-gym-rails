# `ExerciseSection::CodeReview::PrReview::Generation`

The guidance and schema state every limit the ingest checks enforce, for
Independent and Guided PR Review alike (2026-12-16). E2's paid run kept no
PR Review because the checks refused drafts for limits the prompt never
named. Each number and field list is read from the constant or range the
check uses on `PrReview` (or `CodeReview::MAX_PATH_LENGTH` and
`MAX_FILE_LINES`), so a changed limit changes the prompt, and
`pr_review/generation_spec` stubs each constant to prove it.

A prose field's length is asked for at `PrReview.prose_target`, 80% of its
limit: the scenario, the question, each requirement, the reason and each
behavior result. The check and the retry line keep the limit, since two
earlier prompts that stated an exact limit drew drafts just past it
(`docs/decisions/system-design-and-debugging.md`, "PR Review limits stated
in the prompt"). An evidence quote and a file path are copied, not written,
so the schema states their real limits. The path's shape is
`PrReview::PATH_RULE`.

The lengths sit in the schema beside their fields. The structural rules sit
in the guidance: one line with no line break, the key's and behavior
record's exact fields, the requirement number as an integer, the evidence
count, each quote a whole line that appears once in its file without
backticks, the same for changed lines, the behavior results as JSON
strings, and no field beyond the schema. That last line also names
"teaching_note" and "diagram", since shared guidance for every section asks
for them and the context check refuses both as `unexpected_field`.

Two limits are left unstated because they cannot bind: two files of at most
`MAX_FILE_LINES` each stay under `MAX_SNIPPET_LINES` together, and the
concept, bounded by `MAX_REQUIREMENT_LENGTH`, comes from the vocabulary the
prompt lists.
