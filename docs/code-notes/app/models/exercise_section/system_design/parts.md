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
- **Stored steps.** The `parts` list is what `StructuredAnswer` checks a
  `parts:` answer against: step ids, and option ids for a choice step.
- **Written length.** `MAX_WRITTEN_LENGTH` is each written step's share of
  `UserText::MAX_ANSWER_LENGTH`, halved because JSON escaping can double a
  character, with room left for the encoding. It derives from the step
  count, so adding steps lowers it rather than letting a long answer fail to
  save.
- **Readers.** `.stored`, `.options`, `.option_text` and `.answers` serve
  the page, grading and `.context`, which gives `SectionContext` the steps
  and options for the duck and the other pre-submission contexts.
