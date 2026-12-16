# `ExerciseSection::CodeReview::PrReview::Generation`

The guidance and schema state every limit the ingest checks enforce, for
Independent and Guided PR Review alike (2026-12-16). E2's paid run kept no
PR Review because the checks refused drafts for limits the prompt never
named. Each number and field list is read from the constant or range the
check uses on `PrReview` (or `CodeReview::MAX_PATH_LENGTH` and
`MAX_FILE_LINES`), so a changed limit changes the prompt, and
`pr_review/generation_spec` stubs each constant to prove it.

The lengths sit in the schema beside their fields. The structural rules sit
in the guidance: one line with no line break, the key's and behavior
record's exact fields, the requirement number as an integer, the evidence
count, each quote a whole line that appears once in its file without
backticks, the same for changed lines, and no field beyond the schema.

Two limits are left unstated because they cannot bind: two files of at most
`MAX_FILE_LINES` each stay under `MAX_SNIPPET_LINES` together, and the
concept, bounded by `MAX_REQUIREMENT_LENGTH`, comes from the vocabulary the
prompt lists.
