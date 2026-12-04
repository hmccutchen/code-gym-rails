# RecallGeneratedQuestion

The decoder reads version 1 of the persisted dynamic item. It checks the
closed payload shape, concept identity, purpose and bounded text. The
short choice IDs are stable and the stored order is preserved. The
returned value holds a frozen copy so previewing or grading a question
cannot change its saved wording or key.

An absent or invalid payload yields no question. Changes to this format
need a new schema version and a compatible reader for saved questions.
The shared `RecallQuestion` methods define the public shape and scoring
for static and generated items.
