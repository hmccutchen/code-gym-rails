# DailyRecall

The unique learner/date index gives every device the same record for a
local day. The static source holds a bank identity and resolves its exact
version. The dynamic source holds the approved question and its key under
an immutable identity. It resolves the item through the generated
question decoder. A bad stored payload yields no question.

A dynamic reservation progresses through pending, running, and ready.
Selection and exposure timestamps are written separately, once each.
Offering a ready row records the first exposure. Withdrawing a reservation
keeps its original payload if it has one and leaves exposure unset.
An answered row carries a choice and result. Completion is terminal.

Call `offer!`, `withdraw!` and `finish!` under the service's locks.
The account data fate map deletes recall rows before their exercises.

`PREPARATION_ATTEMPTS`, `PREPARATION_BUDGET` and `PREPARATION_STALE_AFTER`
bound a generated question's preparation. `#preparation_abandoned?` reads
the stale window itself, so `DailyRecallPreparation`, `DailyRecallSession`
and `PrepareDailyRecallJob` (whose `limits_concurrency` lasts the budget)
share one value. The reasoning is in
`docs/code-notes/app/services/daily_recall_preparation.md`.
See the [daily recall decision](../../../decisions/daily-recall.md).
