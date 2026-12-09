# Binding an objection to the original review

A missed point's visible position can change when the prose judge combines
entries. The form, finding selector and practice request reader use
`ReviewProseVerdict.original_missed_slots` before filtering blanks. A
malformed original audit yields no claims. A historical
string occupies the first slot. The form token is a digest of response ID,
section, original slot, AI grade and exact claim text. It lets the writer
detect changes to the claim the learner chose. Ownership comes from the
active user's response lookup.

The writer acquires the owner lock before the response lock, rechecks the
token, then saves the server's original claim and grade. Comparing the
normalized explanation as well as that identity makes duplicate form
submissions harmless while preserving different explanations. Account
deletion follows the response foreign key.

Readers of contested positions match the stored grade, text and position.
A changed source or another response with the same wording has its own
identity. See [Review objections](../../../decisions/review-objections.md).
