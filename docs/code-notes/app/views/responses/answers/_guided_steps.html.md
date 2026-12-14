# app/views/responses/answers/_guided_steps.html.erb

The answer area for a Guided section in steps, shared by every kind that
uses `ExerciseSection::GuidedSteps`. A kind's own answer partial reads the
steps with `GuidedSteps.read`, renders this one, and adds anything of its
own after it, as System Design adds its reference design once reviewed.

- **Before submitting.** Radios for a choice step and a box for a written
  one, written into the hidden answer field by the `guided-steps`
  controller. Element ids start with the kind's key in dashes
  (`system-design-...`), so they do not change for System Design.
- **After submitting.** Each step with the learner's choice or text. The
  keyed options never appear here; a kind shows them only once the section
  is reviewed.
- **No steps.** A section without stored steps (an Independent one) gets
  the plain textarea, or its stored answer once submitted.
