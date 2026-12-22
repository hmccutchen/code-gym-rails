# app/prompts/generation_prompt/reminder_guidance.rb

The prompt block that lists the saved learner reminders a new section may
read, and the schema field the model answers with. `ReminderOffer` decides
what is listed; this module only writes it.

## `.render`

Returns an empty string with no offer, so an account without reminders gets
the prompt it always had, byte for byte. Each label, and a term's own text,
reaches the model through `UserText.labelled` as data. The kind and concept
come from closed lists, so they stand outside the tags.

Only the rules for the listed kinds are printed. A section that may read
terms alone is never told how to build a task around a misconception.

The spec holds the longest block, every open reminder at `LearnerItem`'s
limits, under `MAX_BLOCK_CHARS`.

## `.schema`

Adds the field before the closing brace of the kind's own fragment, so no
section kind has to know that reminders exist. A fragment that does not end
in a closing brace raises, since the model would otherwise be told to fill a
field its schema never shows.
