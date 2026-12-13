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
  a step's options; `ExerciseSection::GuidedSteps` reads steps through both.
  `.decode` returns nil for anything that
  is not an object of strings, a part id the section's `parts` list does not
  have, or a choice that is not one of that part's option ids. A section with
  no `parts` list takes no structured answer.
- **Cleaned per part.** `DailyResponse.normalize_answers` never cleans or
  clips the encoded string, through `Kind#clean_answer`. Clipping it could cut
  the JSON in the middle: the page writes a control character as six
  characters (`\u0001`), so a full answer can be longer than
  `UserText::MAX_ANSWER_LENGTH` before decoding and well within it after. NFC
  can break it too, because a combining mark after the `n` of an escaped
  newline composes into `ñ`. `.decode` parses first, then runs
  `UserText.normalize` on each part, so a part holding only an escaped
  invisible character reads as blank. `Kind#decode_answer` then clips each
  part to `Kind#written_part_limit` and saves the re-encoded value.
- **Bounded before parsing.** `.decode` refuses a string longer than
  `MAX_ENCODED_LENGTH` (three times `UserText::MAX_ANSWER_LENGTH`) without
  parsing it. The page clips each written step to its kind's limit, and the
  limits together come to under half the stored limit, so even every
  character written as six stays under three times it; a spec builds that
  worst case from the constants. Anything longer did not come from the page.
- **Fits the stored limit.** `.written_share` splits the stored limit, less
  `ENCODING_ROOM` for the ids and punctuation, across a section's steps, and
  halves it because a stored quote, backslash or newline takes two
  characters. Control characters are stripped after decoding, so no stored
  character takes more than two. `Kind#written_part_limit` defaults to the
  share for the section's own step count; a kind whose page sets one limit
  for every section, as System Design does, overrides it. A re-encoded
  answer still past the stored limit is refused, so no stored answer
  exceeds it.
- **Answered.** An encoding whose answers are all blank counts as
  unanswered; one non-blank part makes it answered.

`StructuredAnswer::Kind` plugs these into the registry hooks
(`clean_answer`, `decode_answer`, `substantive_answer`), so `DailyResponse.answered?` stays
the one authority and only kinds that extend it read the prefix.
`.structured?` takes the section: a value is structured only when the
section has a usable `parts` list and the value starts with `parts:`. On a
section without parts, every answer is plain written text, including one
that starts with `parts:`, and the kind's ordinary rules save and count it.
On a section with parts, a `parts:` value that does not decode is still
refused: it is not saved and does not count as answered.
