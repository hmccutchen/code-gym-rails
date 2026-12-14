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
- **Any kind with steps.** It reads nothing kind-specific: the targets and
  `data-part` ids come from `responses/answers/_guided_steps.html.erb`,
  which every kind with Guided steps renders. It was the
  `system-design-answer` controller until CG-03.3.1.
