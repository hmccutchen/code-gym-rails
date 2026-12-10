# app/models/daily_kind_swap/consequences.rb

The swap picker describes how a preference change affects future recommendations.
It leaves the current exercise unchanged and promises neither a particular next
kind nor a larger future workload.

The pure object takes the pair, place, incoming kind, `KindPreferences`, and
practice-policy display status. The picker reads those inputs once per card.
Stored daily counts, historical set size and capacity brakes do not affect
future recommendation wording.

`sentences` describes the incoming kind's stored weight, exclusion and fourth
pool restrictions. The fourth sentence names only the siblings that leave the
pool, so a fourth that stays regular in the other place is not among them,
since a pair may hold two fourths (2026-12-10). `warning` describes the outgoing kind. An unavailable
practice-policy read suppresses prediction. Whether the outgoing kind stays in
the recommendation pool comes from `ExerciseSection.pickable` for the proposed
pair, never from a local `fourth?` test: a fourth leaves the pool whenever the
proposed pair holds any fourth, whether that fourth is the incoming kind or
the one staying. A stored outgoing exclusion is named next. Otherwise the
outgoing kind remains eligible for future recommendations.

A single exercise cannot share a concept with another planned section, so the
old pair-sharing calculation and same-day promise are removed. Historical sets
keep their own content and recorded pair.
