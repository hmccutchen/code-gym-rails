# Finding-specific practice

A finding describes one consequential point in a submitted engineering answer. The original response, section, essential gap and evidence belong together. A later result concerns that finding only when both the delivered task and the learner's answer supply evidence about its criterion. Another miss in the same answer can still lower the overall grade.

## Compatibility release

PR 1 introduced the storage and optional contracts before learner actions or scheduling writers. Historical reviews stay in their original format. Evaluate a historical source on demand and omit it when its existing evidence cannot identify the criterion reliably. Reading a review or a recall objective must not create a finding. The existing mastery journal and schedule-note formats retain their own version rules.

Deploy the additive migration before loading application code that includes findings in account deletion. Verify compatible web and worker readers before deploying a later writer. Once findings exist, retain their table, source responses and deletion support on rollback. Do not backfill old reviews, run a paid evaluation or enable learner interactions as part of this release.

## Stored source and learner choice

A saved practice belongs to the learner through its source response. A unique index on response and section allows one saved finding even if the recorded positions change. The snapshot retains the original zero-based essential gap position. The source snapshot keeps the finding key, criterion ID and version, concept and bucket, original finding, and bounded quotes from the visible artifact and submitted answer. Creation compares these values with the validated source. They are immutable afterward. Readers revalidate the snapshot before presenting it as a learning objective. Deleting an account also deletes its practice rows before their source responses.

The record stores its lifecycle status. A scheduled finding requires the time the learner accepted it, so later scheduling can order competing requests by acceptance. Only an explicit learner action materializes a finding. Reading a review or a recall objective leaves storage untouched.

## Evidence boundaries

Engineering work and recall have different evidence. Recall can read a bounded reinforcement or retention objective. Its answer updates recall history only. A later immediate application will be cued by the preceding review. A subsequent normal-demand application can satisfy the specific finding when the submitted answer demonstrates the reasoning. Ordinary difficulty alone cannot establish independence, transfer or durable retention.

Scheduled practice owns learner decisions about a future starter. Scheduled practice uses the ordinary starter and honours existing locks. Three active scheduled findings is the learner's limit, and replacing one requires an explicit choice. The oldest eligible acceptance precedes unrelated variety after at most one owed maintenance opportunity. Immediate practice needs separate storage for its frozen attempt and must leave daily evidence intact.

## Targeted generation and judgment

An internal caller may pass a validated finding source to ordinary judged generation. It is read again through the owner's submitted response. Only a single compatible planned kind, its own concept and a permitted mode can carry it. Unsupported plans stop before drafting. The ordinary generator and scoped retries receive a short, versioned behavioral criterion. They receive neither the previous answer nor its assessment through the finding input.

The judge receives the same kind-specific level definition and lock as ordinary grading of the draft. The freshness check compares whole artifacts, preserving words in prose. For the supported Ruby snippets it compares tokens, allowing renamed receivers and the directly cited association reader in a per-parent query. Changes to operations, keywords or literal values remain visible to the comparison. Two different applications can share a requirement.

The existing section judge sees an allowlist of the new public task, the prior public artifact for a freshness comparison, and the applicable criteria. It independently identifies the single criterion the task requires and cites a unique public span. It can also reject. A target cannot ship on an unjudged fallback, a changed topic, a near-copy, an unverified edit, or a failed check. Rejection uses the existing kind-specific retry budget. The verified result travels beside the judged set with its source identity, criterion version, fresh anchor and digest of the final ingested section. It is private to the caller. Only a new automatic starter can select a saved finding. Explicit additions and regeneration continue through their ordinary paths.

## Scheduled practice

Today and History offer **Practice next session** or **Not now** beneath a qualifying section. Dismissal leaves the choice accessible in the original review. Progress shows scheduled findings, recent restorable choices and recent evidence of improvement. Accepting a fourth finding requires explicitly selecting which existing priority to defer. Every mutation takes the owner lock and compares the submitted choice with the current state. A repeated acceptance keeps its original place in the queue.

At capture, the starter reads the learner's accepted findings in acceptance order. A finding must fit an eligible kind, the chosen language, the actual variant and the exercise demand. Skip an incompatible candidate and try the next. A newly accepted finding waits for a subsequent capture. Add and regeneration preserve unrelated choices and the existing daily workload.

Commit attaches the independently judged target and acceptance identity to private top-level exercise plan notes. The existing versioned practice-schedule envelope retains its format. A generated draft, a failed provider call or a cancelled acceptance cannot record finding delivery. Regenerating away the target removes its binding. An unanswered or missed opportunity leaves the finding scheduled. A learner can defer or cancel it.

Before submission, Today tells the learner when a particular exercise follows up on a finding they scheduled. The message describes the reason the exercise was selected at generation time. It omits the source review, target criterion and suggested answer so the learner can attempt the fresh problem. Additional exercises and maintenance turns have their own selection reasons. A later change to the learner's queue does not rewrite the reason a delivered exercise appeared.

The ordinary grading call can nominate one grounded source on an eligible section and can assess a committed target. Under the existing review claim and owner lock, the saved acceptance, artifact, answer and criterion must still agree. The ordinary mastery receipt and the finding-specific result are written in the same review transaction. Grounded success on a simplified exercise earns feedback and keeps a normal-demand retry due. A grounded normal-demand result can close the matching acceptance. A cancelled or subsequently reaccepted request cannot be consumed by an older review. The original submission and review are never reopened.

On Progress, a scheduled result compares the original and later answer excerpts alongside the recorded support. The interval counts calendar days between the two exercise dates. It says when the exercises occurred and gives no additional weight to the result. Only an uncontested source qualifies for the comparison. A later objection leaves the historical assessment, scheduled result and mastery receipt intact.

PR 2 uses PR 1's existing table. Deploy this writer only after verifying the additive migration and compatible readers on both web and worker. Once there are saved choices, preserve the table and the finding-aware account-deletion path during rollback.

## Immediate practice

**Practice now** opens one short application of the reviewed reasoning. The learner can return to the attempt from the original review. The two-to-five-minute estimate describes the intended task size. There is no timer. Choosing immediate practice leaves the learner's scheduled priorities in place.

Immediate generation supports four validated criteria across three exercise formats. Single-snippet Code Review covers per-parent association queries and partial writes. Plan Review covers an unrequested behavior change. Coding Challenge covers mutation of the caller's input. Mixed-language learners can practice in the source exercise's language. A paused concept, incompatible language or unsupported host omits the immediate option. Existing scheduled choices use their own eligibility checks. Historical sources pass the same validation as scheduled practice.

The source finding owns one attempt. Reopening it returns the stored task or its result. The first accepted answer is frozen before grading begins. A failed grade can be retried against that same answer and artifact. The attempt has its own claim and evidence. A daily exercise, response, or mastery receipt is never created for it.

A verified success describes what the learner demonstrated just after seeing the review. Its evidence belongs to this attempt. The learner can separately schedule a later exercise through the existing finding controls. Immediate work does not service a retention check, resolve a scheduled finding, or count toward daily difficulty progression or streaks.

Progress can compare the original answer excerpt with the one that addressed the same point in a cued attempt. It considers the learner’s three most recently started attempts with a completed, addressed result. It rechecks the source claim, criterion, artifact and cited answer before displaying either excerpt. A contested or unverifiable source contributes no comparison. The original review and completed attempt remain accessible through their existing links.

The comparison dates the original exercise and the start of the immediate practice. A learner can resume or retry grading on another day, and the immediate record has no separate submission timestamp. Neither date establishes delayed recall or independence.

The web pre-deploy migration creates the attempt table before the web process handles its routes. Account deletion removes attempts through the database foreign key when the parent findings are deleted, including from compatible earlier application code. Workers continue to schedule and grade daily work without reading attempts. Preserve the table on application rollback once it contains learner work.
