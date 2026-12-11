# app/models/concerns/debugging_stages.rb

`DebuggingStages` reads and writes `daily_responses.debugging_stages`, where
a Debugging section's stage answers are frozen before the next stage's
evidence is shown. It copies `PseudocodeRounds`: per-section state in its own
jsonb column, keyed by section.

Each section holds a list of `{ "answer", "frozen_at" }` entries in stage
order. The reader stops at the first entry it cannot read, so a later stage
never counts while an earlier one is missing. A malformed value reads as no
stages, and so does a process whose loaded schema has no column yet.

**Freezing a stage.** `#freeze_debugging_stage!` runs under
`DailyExercise#with_response_locked`, so it takes the user, exercise and
response locks in the usual order. It returns a `Freeze` value built under
the lock, for `ResponsesController#debugging_stage` to map without reading
the row again. A reveal or a repeat carries the frozen stage as stored (with
its number), the open stage, the stage count, the open stage's draft as
stored, and the section with its frozen stages (`open_section`), from which
the reply's scaffold for a Guided stage is read without reading the row
again; a refusal carries only its status:

- `:stale`: the response moved, or the page shows another set.
- `:submitted`: stages are open only before submitting.
- `:repeated`: the stage just frozen was posted again; the reply is the same
  reveal with the stored answer and the open stage's stored draft, which may
  be another tab's next-stage work. The page shows both and saves the draft
  back unchanged, so a retried request or a second tab changes nothing.
- `:stage_mismatch`: the posted stage is not the open one.
- `:last_stage`: the last stage is frozen only by submitting.
- `:blank`: nothing to freeze after normalizing, which includes a Guided
  stage's untouched questions.
- `:not_staged`: the section is not active or has one stage.
- `:revealed`: the answer was frozen and the draft cleared.

It freezes the text the page posted rather than the saved draft, so typing
that has not been autosaved yet is kept.

**Stale tabs.** An autosave names the stage the page shows
(`response[stages][key]`, read as 1 when missing). `#stage_shown?` compares
it with the open stage under the lock, so a tab that still shows an earlier
stage gets autosave's 409 and cannot write over the new stage's draft.
`DailyResponse#draft_token` also covers the frozen counts, so an offline
copy whose token is from before a freeze is not restored by its token. The
copy can still come back through the other restore rule, when its draft
scope matches and the rendered answers equal one of the saves it lists as
unconfirmed (`code_gym/draft_store`). That comparison reads answers and
ratings, not the stage, so a stage 1 copy can be restored into the stage 2
box when the rendered stage 2 draft equals a stage 1 save it lists, such as
an empty one. The restored text then saves as the stage 2 draft, since the
next autosave names stage 2, and never changes the frozen stage. Making the comparison read the stage is left out of
CG-01.13. The draft scope is unchanged, since changing it would empty the
duck threads.

**Reading the section.** `#section_with_stages` is the stored section with
the frozen stages added by the kind's `.with_frozen_stages`. It is the one
reader for `DailyResponse#answered?`, `#answer_for`, `#answer_in_words` and
the review's day and section prompts, which pass the exercise's own section.
`DailyResponse#section_data` is left as stored. `#open_debugging_stage` asks
the kind's `.open_stage`, which is 1 for every kind with one stage, and both
the freeze and submit ask `.staged?`.

**Submitting.** `#freeze_open_stages_on_submit` appends the open draft, even
an empty one, to each staged section and clears the draft. After submit the
frozen count is the number of stages reached, which grading reads.
