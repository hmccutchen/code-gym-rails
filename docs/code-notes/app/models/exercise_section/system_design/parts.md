# app/models/exercise_section/system_design/parts.rb

A Guided System Design section breaks the design into 3 to 5 steps and ends
with a synthesis the learner writes in their own words.

- **From the provider.** A choice step has `prompt`, `best_option`,
  `other_options` (1 or 2) and `why`; a written step has `prompt` alone.
  `synthesis` is a field of its own. `.usable?` is the boundary check, run
  from `SystemDesign.reject_unusable!`, which hands it the kind's two
  length predicates: `short_text:` for prompts, options and the synthesis,
  `key_text:` for `why`.
- **Arranged once.** `.arrange!` runs from ingest after the section is
  accepted, as Design Comparison's does. It rolls each choice step's option
  order, names the options `a`, `b`, `c` by position (`OPTION_IDS`, one letter
  for the best option and one for each other option `OTHER_OPTION_COUNT`
  allows), and moves the best
  option's id and `why` into `answer_key.parts` under the step's id
  (`part_1`, `part_2`, ...). The synthesis becomes the last step, id
  `synthesis`, with no options. The page and the judge then see only the
  steps and options, never which option is best.
- **Stored steps.** `StructuredAnswer.steps` is the one shape check for a
  stored `parts` list (a non-empty list of hashes, each with a string id),
  and `StructuredAnswer.options` the one for a step's options. `.read` and
  `StructuredAnswer`'s own answer check both use them, so the two never
  disagree about which stored list is valid.
- **Written length.** `MAX_WRITTEN_LENGTH` is
  `StructuredAnswer.written_share` for the most steps a section can have
  (`PART_COUNT.max` choices or written steps, plus the synthesis), so every
  section gets the same limit and adding steps lowers it.
  `SystemDesign.written_part_limit` returns it: the page's `maxlength` reads
  it there, and the server clips each written step to it after decoding, so
  a full Guided answer always fits `UserText::MAX_ANSWER_LENGTH`.
- **One reader.** `.read(section, answer)` returns a `Step` per stored
  step: its number, prompt and options, what the learner gave (decoded from
  the answer), and its entry in `answer_key.parts`. The page, grading
  (`SystemDesign.review_context`) and `.context` all read through it.
  `Step#sample_text` is nil when the keyed id names no option, so the page
  shows nothing for that step rather than a blank label.
- **In words.** `.in_words` turns a Guided answer into "Step N: prompt" and
  the chosen option's text or the written text, with no key. It backs
  `SystemDesign.answer_in_words`, which the explanation, follow-up and
  learner item prompts read in place of the raw `parts:` string. It returns
  nil for an answer that does not decode, and the kind then hands on the
  answer as stored.
- **Before review.** `.context` gives `SectionContext` the steps and
  options for the duck and the other pre-submission contexts, never a
  step's key.
