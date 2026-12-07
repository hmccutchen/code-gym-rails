# app/services/exercise_addition_lifecycle.rb

`ExerciseAdditionLifecycle` holds the class-level helpers that moved unchanged out of `ExerciseAdditionRequest` (#890): `claim_key`, `current?`, `with_locked`, `recover!`, `recover_locked!` and `fail!`. The request, `GenerateAdditionalExerciseJob`, `PracticeGeneration::Addition` and three controllers all call them here. The locking rules they follow are in `exercise_addition_request.md` ("Locks and recovery"); `spec/services/exercise_addition_lifecycle_spec.rb` pins the order user, exercise, response, addition.
