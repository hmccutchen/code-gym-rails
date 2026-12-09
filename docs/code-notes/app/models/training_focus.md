# TrainingFocus

The Setup form and its writer share the list of supported keys. Reading a
legacy `users.focus_areas` value for display never normalizes the stored
profile. The signed baseline identifies the owner, stored focus and
`training_focus_revision`. Changing the focus advances the counter under
the same owner lock and in the same database update. An intervening
change that returns to the original value still invalidates the old form.
An unchanged save with a current baseline keeps its revision.

See [Optional training focus](../../../decisions/training-focus.md).
