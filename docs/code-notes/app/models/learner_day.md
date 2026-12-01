# app/models/learner_day.rb

`LearnerDay` builds the post-submission explain box and chooses its default
section from the values supplied by `LearnerNoteQuestions`. It reads no
records. `learner_notes_isolation_spec` protects that boundary.

`POST /learner_explanation` logs whether the saved section was the default.
It asks `.default_section` for that value without building the box.
