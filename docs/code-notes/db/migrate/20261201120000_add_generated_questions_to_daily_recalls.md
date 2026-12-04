# AddGeneratedQuestionsToDailyRecalls

The compatibility migration gives pre-release inserts the static source
default and preserves the uniqueness of an account-local date. Generated
rows can reserve the date before selecting or exposing a question. The
database checks that each state has the expected payload, timestamps and
outcome. The generated question decoder checks the contents of the
payload.

Rollback takes the table lock before checking for generated rows, so a
concurrent reservation cannot slip through while the new fields are being
removed. Keep the compatible schema and reader once a generated row exists.
The migration uses a short lock timeout so it can fail and be retried if
another transaction holds the table.
