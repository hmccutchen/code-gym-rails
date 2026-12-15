# app/models/progress_standing_evidence.rb

Progress context is separate from historical verdict selection. The ledger
selects source identities; this reader batch-loads only selected owner-scoped
responses with their original reviews, recorded assistance and exercises and
objections. Ratings-only review projections omit the original missed claims
needed by `ReviewObjection`, including validated `graded_prose`.

Existing `ReviewObjection` and `SectionAids` readers supply contextual facts.
Neither assistance nor an objection recalculates a historical standing. No
provider, writer, confidence model or second ledger is involved. The page
renders compact metadata and owned History links within its existing groups.
