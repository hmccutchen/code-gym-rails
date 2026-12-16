# app/javascript/controllers/guided_steps_controller.js

The `guided-steps` controller writes a Guided answer in steps (System
Design's today) into the section's one hidden answer field, so autosave, the offline copy,
the draft token and the 409 checks treat it like any other answer.

- **Encoding.** `parts:` followed by a JSON object from step id to answer,
  in page order, holding only the steps with an answer. That is the order
  and form `StructuredAnswer.encode` writes, and the server encodes with
  `JSON.generate`, which writes characters such as `<` and `&` as
  `JSON.stringify` does, so a saved answer reads back unchanged. No answer
  at all writes an empty field, which counts as unanswered.
- **Restoring.** `show` fills the radios and boxes from the field when the
  answer form restores an offline copy. `connect` adopts anything typed or
  picked before the module loaded, as the comparison answer does.
- **No rule here.** The controller does not decide whether the answer
  counts. The server's `answered_sections` reply does.
- **Reveal after step 1.** When the partial sets a `lead` value (a kind
  with `GuidedSteps::Config#reveal_after_first`, only Code Review), the
  `held` steps stay hidden, and the `heldNote` line shows, until the lead
  step has a non-blank answer. The server renders the first state from
  `GuidedSteps.held_ids` and holds the same steps back from the duck; the
  controller repeats the one check, "step 1 is not blank", on each edit so
  the steps appear without a round trip. The owner chose a page rule for
  this on 2026-12-16. Clearing step 1 hides the steps again and keeps
  their answers.
- **Any kind with steps.** It reads nothing kind-specific: the targets and
  `data-part` ids come from `responses/answers/_guided_steps.html.erb`,
  which every kind with Guided steps renders. It was the
  `system-design-answer` controller until CG-03.3.1.
