# Finding source evidence

Only a submitted, owned, answered core section that counts as mastery evidence can supply a source. The section's frozen concept and bucket must match the visible exercise. A valid current rubric grade of beginner or developing must agree with a single distinct essential position in the original missed list. The source and the review takeaway use the same positional checks, including after a prose edit. The finding must still appear uniquely and intact in the displayed review. The takeaway alone applies its short-sentence presentation rules. A follow-up question on that section no longer withholds the finding; only a formal objection to the original miss does, through `#contested?` (owner decision D3, 2026-12-11, in `docs/decisions/targeted-teaching.md`). `RecallObjectives` still leaves out a reinforcement objective whose source section has a follow-up, as it did before.

An explicitly requested source-aware grade can nominate one versioned criterion. Its short public-artifact and submitted-answer quotations must each address exactly one location and both must appear intact in the essential miss. Quotes, a concept tag and a grader's opinion are evidence for a practice proposal. They cannot establish mastery. A malformed or declined proposal stops there. The source fingerprint includes the owner, original response, section, date, rubric position, finding, citations, whole stored section and whole submitted answer. Revalidation uses the owner's source response and this identity.

| Exercise | Current source eligibility |
| --- | --- |
| Code Review | Ordinary single-file application excerpts with an attributed per-parent association query or partial dependent writes. The two criteria address different mistakes. Supplementary Bug Hunt, multi-file and PR Review do not supply this contract. |
| Plan Review | A cited step introduces an unrequested behavior change. |
| Coding Challenge | A cited requirement preserves the input array and the implementation mutates it. A narrow historical Ruby form is also eligible. |
| Design Comparison | Its pick and justification need an attributable criterion for a deciding fact. |
| Security Review | A supported criterion would need to distinguish the unsafe path and its preconditions. |
| Architecture | A supported criterion would need to attribute a miss to one stated constraint among defensible design choices. |
| Pattern | A pattern name alone gives no evidence about a particular implementation decision. |
| Ambiguity Hunt | A supported criterion would need to distinguish which ambiguity changes the outcome. |
| Pseudocode to Code | A supported criterion would need to distinguish the learner's plan from its translation. |
| System Design | An Independent section's design misses a cited requirement or constraint. A Guided section is not mastery evidence and supplies no source. |
| Parsons Problem | The fixed score measures block displacement and supplies no individually attributable essential miss. |

For historical Ruby Challenge answers, the reader can establish a concrete contradiction using the original question, answer, and review. The question explicitly requires preserving the input array. Prism must parse one method with one required argument and a single direct in-place operation on that very argument. The essential miss must identify the same call and assert the change to the input. Alternative argument names and supported mutators are accepted. Copies, conditional paths, comments, multiple methods, compound answers and uncertain feedback abstain. The reader performs no code execution or writes. Other old review shapes with insufficient attribution continue through ordinary concept practice.

`FindingSource.for` checks for an objection to this exact source before
offering more practice. `FindingSource.as_graded` verifies the original
evidence for an exercise already delivered. Readers of past results and
graders of delivered work use that original evidence. See
[Review objections](../../../decisions/review-objections.md).
