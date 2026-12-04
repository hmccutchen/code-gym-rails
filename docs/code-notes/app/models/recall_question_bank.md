# RecallQuestionBank

The repository bank is loaded with YAML aliases disabled, validated at
the boundary and frozen. Offers use the latest version of each ID.
Outcome decoding uses the exact stored version. Keep earlier versions
and their fixture fingerprints when adding a version.

`public_payload` contains the question identity, stem and choices.
Correctness, explanation, source pointers and conflict metadata stay
outside that projection. `learn_text` exposes current question copy to
the repository's hand-written prose checks.

See the [authoring and review requirements](../../../decisions/daily-recall.md#authoring-and-reviewing-the-bank).
