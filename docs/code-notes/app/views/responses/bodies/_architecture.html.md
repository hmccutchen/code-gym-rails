# app/views/responses/bodies/_architecture.html.erb

## The inline reference

Before submission the partial reads the reference only through
`kind.visible(data)`, as the Debugging answer partial reads its stages. For
a Guided section `ExerciseSection::Architecture.visible` drops the
reference, since its explanation and per-option tradeoffs answer the steps,
so the unsubmitted page leaves it out. Once the day is submitted it renders
from the stored section, so the submitted dashboard and History show it in
either mode. The partial holds no rule of its own about which sections hide
it; `.reference_held_until_submitted?` on the kind is that rule. See
`docs/code-notes/app/models/exercise_section/architecture.md`.
