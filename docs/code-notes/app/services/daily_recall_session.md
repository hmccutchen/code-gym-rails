# DailyRecallSession

An offer can persist an exposure, so the dashboard requests it with a
POST once the exercise is available. Lock the user before choosing their
local date, then lock the current exercise and any daily recall record.
This serializes offer and completion across devices and uses the same
user-first order as account deletion. The database unique index also
protects the one-record-per-date invariant.

The service reads prior answered submitted concept tags and bounded
recall history under the owner. If the bank has no safe candidates, it
omits the offer before reading either history. The row resolves a static
question by exact bank version or a generated question from its saved
payload. The service stamps a ready question's first exposure under the
same lock. The generated question must still match the original exercise
ID, local date, draft scope and manifest revision before delivery or
feedback. An unexposed reservation cannot be completed. Static questions
continue to use the bank's existing safety checks.
See the [daily recall decision](../../../decisions/daily-recall.md).
