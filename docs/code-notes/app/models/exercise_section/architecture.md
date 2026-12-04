# Architecture recall context

Architecture opts into recall when a section has a usable question,
scenario and two or three usable options. The per-item allowlist
supplies the eligible architecture concept. Every active section must
also clear the separate overlap checks in `RecallSafety`.

A human technical reviewer must approve any new positive context and
its exclusions before launch. See the [daily recall decision](../../../../decisions/daily-recall.md).
