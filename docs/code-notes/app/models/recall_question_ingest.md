# RecallQuestionIngest

The provider writes the question's text only. It replies with `stem`,
`correct_answer`, two or three `distractors` and `explanation`, and any
other field fails the reply. The concept, bucket and purpose come from the
objective the server picked, so a reply cannot move a question to another
concept.

The server shuffles the answers and gives them ids a to d in the order
shown. The provider never chooses which id is correct, so the correct
answer cannot settle into one position.

A stem that already contains the correct answer, compared without case or
extra spaces, is refused. The finished payload must load through
`RecallGeneratedQuestion`, the same check the stored row runs, so the
limits live in one place.
