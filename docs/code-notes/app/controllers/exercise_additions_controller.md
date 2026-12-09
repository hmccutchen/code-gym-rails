# app/controllers/exercise_additions_controller.rb

Acceptance delegates to `ExerciseAdditionRequest` and maps each outcome to an
explicit HTTP result. The status endpoint only reads the current or held set,
checks the displayed scope and manifest, and returns operation state plus safe
HTML for missing cards. It does not recover expired jobs or save answers.

The status reply describes the saved response alongside the structure. The
answer form uses the structure to insert missing cards, then calls
`POST /responses/readiness` to check the visible draft. Keeping those reads
free of draft writes protects edits saved by another tab.

`available_choices` lists the tokens the current picker can submit.
`available_kinds` keeps the registered section keys that older pickers expect.
The operation reports its base kind and, for a named request, its selected
variant. The private PR Review case stays in the grading and generation paths.

Original inputs and their answer keys remain outside the returned card HTML;
only newly appended cards are rendered through the usual section partial.
Ownership, draft scope and manifest checks still precede rendering.
