# app/models/structured_answer.rb

A Guided exercise asks a few parts: some are a choice between options, some a
short written answer. The answer is still one string per section, so
autosave, the offline copy, the draft token and the 409 checks work as they
do today. The string is `parts:` followed by a JSON object from part id to
answer.

- **Canonical.** `.encode` writes the parts in the section's own order, so
  the same answer always saves as the same text.
- **Checked against the section.** `.decode` returns nil for anything that
  is not an object of strings, a part id the section's `parts` list does not
  have, or a choice that is not one of that part's option ids. A section with
  no `parts` list takes no structured answer.
- **Answered.** An encoding whose answers are all blank counts as
  unanswered; one non-blank part makes it answered.

`StructuredAnswer::Kind` plugs these into the registry hooks
(`decode_answer`, `substantive_answer`), so `DailyResponse.answered?` stays
the one authority and only kinds that extend it read the prefix. A plain
written answer to such a kind is read as before.
