# DailyRecall

An offer holds the exact bank identity and the exercise scope and revision
observed when it was first selected. Those fields are immutable. The
unique account/date index gives all devices one record for a local day.
Selection and exposure timestamps describe server delivery. Completion
has its own timestamp and only an answered row carries a choice and score.

Call `finish!` under the service's locks. A terminal row keeps its first
outcome. The account data fate map deletes recall rows before deleting
their exercises. See the [daily recall decision](../../../decisions/daily-recall.md).
