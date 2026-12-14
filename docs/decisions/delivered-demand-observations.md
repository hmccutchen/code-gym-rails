# Delivered demand observations

The first delivered-demand observation uses the existing ordinary single-snippet Code Review judge. It compares the reasoning required by the public task with the captured kind-level definition and returns matches, below, above or uncertain. The observation is descriptive and changes neither generation acceptance nor learner progression.

The optional result requires a bounded explanation and, except for uncertainty, one exact unique quote from the public snippet, scenario or question. Missing or malformed evidence contributes no observation and never invalidates an otherwise valid ordinary verdict. A server envelope binds the result to version 1, the requested rung, the actual definition text and a digest of the public task. A quote proves where the explanation refers; it does not mechanically establish the correctness of the model's difficulty judgment.

Only a kept, unedited final artifact receives an observation. Rejected, dropped, edited, provider-fallback and unsupported artifacts contribute no claim. No extra provider call or retry is added. Fresh generation replaces the private plan notes; additions merge only their own kind's observation while retaining other kinds. The sidecar lives under `plan_notes.demand_judgments`, outside exercise content and the practice-schedule envelope.

Progress reads observations only for the learner's own answered, assessed work and rechecks their envelope against the frozen task and saved requested rung. Older tasks and invalidated evidence simply have no observation. The display exposes a short status, leaving the private explanation and quoted artifact outside the page. No historical backfill occurs.

Initial coverage is ordinary application Code Review with a single snippet, including supported source languages. Multi-file Code Review, Bug Hunt, Authentic PR Review, finding-specific judging, immediate practice, other exercise kinds and edited tasks remain unverified by this contract. A later contract can add coverage while preserving explicit uncertainty. This milestone does not change mastery, retention, held-rung evidence, difficulty suggestions or promotion thresholds.

Simpler or Guided work does not become normal-demand merely because a judgment matches the requested definition. Existing `SectionDemand` and assistance readers keep their own authority. An observation can be inaccurate despite grounded citations, and must not serve as an automatic promotion gate.
