# app/models/structured_answer.rb

A Guided exercise asks a few parts: some are a choice between options, some a
short written answer. The answer is still one string per section, so
autosave, the offline copy, the draft token and the 409 checks work as they
do today. The string is `parts:` followed by a JSON object from part id to
answer.

- **Canonical.** `.encode` writes the parts in the section's own order, so
  the same answer always saves as the same text. It uses `JSON.generate`,
  not Rails' `to_json`, which writes `<`, `>` and `&` as `\u003c` and the
  like: the page builds the same string with `JSON.stringify`, and the two
  must agree for a saved answer to read back as the text the page sent.
- **Checked against the section.** `.steps` is the one check that a
  section's stored `parts` list is usable, and `.options` the one reading of
  a step's options; `SystemDesign::Parts` reads steps through both.
  `.decode` returns nil for anything that
  is not an object of strings, a part id the section's `parts` list does not
  have, or a choice that is not one of that part's option ids. A section with
  no `parts` list takes no structured answer.
- **Cleaned per part.** `DailyResponse.normalize_answers` cleans the whole
  string with `UserText.clean` first, but a JSON escape such as `\u202e`
  survives that and turns back into the character once parsed. `.decode`
  runs `UserText.normalize` on each part after parsing, so a part holding only
  an escaped invisible character reads as blank, and the re-encoded value is
  what gets saved. The length limit stays on the whole string, which per-part
  cleaning only shortens.
- **Answered.** An encoding whose answers are all blank counts as
  unanswered; one non-blank part makes it answered.

`StructuredAnswer::Kind` plugs these into the registry hooks
(`decode_answer`, `substantive_answer`), so `DailyResponse.answered?` stays
the one authority and only kinds that extend it read the prefix.
`.structured?` takes the section: a value is structured only when the
section has a usable `parts` list and the value starts with `parts:`. On a
section without parts, every answer is plain written text, including one
that starts with `parts:`, and the kind's ordinary rules save and count it.
On a section with parts, a `parts:` value that does not decode is still
refused: it is not saved and does not count as answered.
