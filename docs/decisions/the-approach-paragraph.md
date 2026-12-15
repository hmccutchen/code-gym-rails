# The approach paragraph

The trial was approved on 2026-11-03 and originally ran behind the
`REVIEW_APPROACH_PARAGRAPH` switch. The CG-05 retirement makes the enabled
prompt permanent.

The graded section prompt asks for a short paragraph in `next_step`. It says
how an experienced engineer would start on this kind of problem and where
the answer did or didn't follow that start, then names one thing to study.
A walkthrough of an unanswered section leaves out the part about the answer.

## Switch retirement

[Issue #834](https://github.com/hmccutchen/code-gym-rails/issues/834) tracks
this retirement as its own PR. The first ten quality observations remain
unreported. The PR stays in draft pending confirmation that the trial
passed the stop rule below or explicit owner authorization to proceed
without the report. The prompt snapshots verify the enabled prompt's text.
The trial checks the quality of actual replies.

After the retirement deploys, the owner can remove the unused
`REVIEW_APPROACH_PARAGRAPH` variable from the Railway web service.

## Decisions

- **It reuses `next_step`.** `DailyResponse::AI_REVIEW_FIELDS` gains no entry, and `ai_review` gains no key, so the page, the email, the prose judge and the follow-up prompt carry the paragraph with no change. The cost is one field holding two ideas, the approach and the study step. A separate `approach` field would be cleaner, but it would add a stored key, which this change rules out.
- **The label is "Approach and next step"**, the value of `review.fields.next_step`. Existing reviews with a one-sentence next step still render under that label. The follow-up prompt's summary line uses the same label.
- **The grader writes the paragraph from what it already sees.** It never draws on `SectionKindGuide`, which doesn't reach a provider prompt. A per-kind hint would be new per-kind text, so there is none.
- **Unchanged**: the prose judge's prompt and route, so its activation gate isn't triggered, and `RUBRIC_VERSION`, since a rating means what it did.

## Isolation

The grader sees what it saw before: the problem, the answer, the self-rating, the pitched-at rung and the grading note, plus the answer keys of an ambiguity hunt and a design comparison, as it always did. Grading never runs before submission, because `ResponseReview` returns `:not_submitted` before any call. The paragraph renders only where `next_step` does, on a submitted review. Generation, the duck and the section judge don't read review prose, and no log line carries it: the grade reply is parsed with `log_raw: false`.

## Expected cost

The original trial estimated an added $0.002 to $0.007 per graded section
and $0.005 to $0.03 per day on Claude Sonnet 5.5 at high effort. The
Account page shows recorded Claude costs.

## Trial checklist

For each paragraph written during the trial:

- **Specific**: it's about this problem, not advice that would fit any problem of the kind.
- **Correct**: the how-to-start advice is right for this problem.
- **Not repeated**: the same advice doesn't come back, near word for word, on other days.
- **Judge**: note whether the prose judge shortened it. Compare the stored `next_step` with the original kept for audit (`ReviewProseVerdict::ORIGINAL_KEY`).
- **Parsons and pattern**: it reads sensibly on a Parsons problem, whose rating is fixed and whose answer is an order of blocks, and on a pattern section.

## Stop rule

Check the first 10 trial paragraphs against the first two checklist items.
More than 2 generic or wrong paragraphs fail the trial. The trial remedies
were to tighten the `next_step` line in `ReviewPrompt` or turn the switch off.
