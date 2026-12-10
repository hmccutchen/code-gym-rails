# RecallObjectivePick

The pick is pure: `DailyRecallPreparation` reads the objectives, the
encounters and the recall history, and hands them in as values.

An objective needs an earlier answered encounter with the same concept and
bucket, the rule `RecallEncounters` also applies to the static bank. A
concept one of today's sections carries is left out by name, whatever its
bucket, so the question cannot rehearse today's concept. The finding today's
exercise targets is left out too, since that exercise already practises it.

Ordering puts the least recently recalled concept first, then reinforcement
before retention, then concept, bucket and finding key, so the same inputs
always give the same pick.
