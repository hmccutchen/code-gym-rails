# DailyRecallSession

An offer can persist an exposure, so the dashboard requests it with a
POST once the exercise is available. Lock the user before choosing their
local date, then lock the current exercise and any daily recall record.
This serializes offer and completion across devices and uses the same
user-first order as account deletion. The database unique index also
protects the one-record-per-date invariant.

The service reads prior answered submitted concept tags and bounded
recall history under the owner. If the bank has no safe candidates, it
omits the offer before reading either history. A question's stored ID and version
resolve its exact text and choice IDs on completion. A changed exercise
and the account's current language access are checked again before an
existing offer is returned or completed, and before feedback is returned. The recorded
`draft_scope` and `manifest_revision` describe the original offer.
See the [daily recall decision](../../../decisions/daily-recall.md).
