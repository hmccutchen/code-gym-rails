# config/locales/en.yml

## provider_failures

Each kind of provider failure has one sentence group, rendered when a page is read (`ProviderFailureText`). The group's keys sit directly under the kind, and a kind with no `next` entry shows no next step.

The placeholders mean:

- `%{outcome}`: the surface's line from `outcomes`.
- `%{provider}`: the provider's label.
- `%{time}` and `%{day}`: the reset, in the reader's zone.
- `%{wait}`: a short wait, in words.

## date and time formats

Pages and emails write a date with `l(value, format: :name)`, so each shape is
set once under `date.formats` or `time.formats`. A `Date` reads `date.formats`
and a `Time` reads `time.formats`. A call site that shows only a day or a month
of a `Time` passes `.to_date` first, so the day shapes (`month_day`, `month`,
`short_month_day`) live only under `date.formats` and no shape is listed twice.
`time.formats` keeps only `long`, which shows the hour.
Rails' own English formats pad the day (`November 03, 2026`); `long` here
overrides them with `%-d`, as every other format does.

`ProviderFailureText` and `PushNudgePlan` still call `strftime` for an hour or
a weekday on its own.

## Daily recall

`daily_recall` holds controls and status copy. The versioned question
text, choices and explanations live in the repository bank. The privacy
keys describe recall storage and account deletion.

## Support modes in Add and Setup

Each kind with support modes has a Guided and an Independent choice under
`sections.<kind>_guided` and `sections.<kind>_independent`, each with a
`name` for the Add list and the Setup select and a `short` line for Add.
The names follow one pattern: the kind's name, then ", guided" or ", on
your own". Setup labels the select with `exercise_mix.variant_label.<kind>`
and explains Automatic with `exercise_mix.variant_note.<kind>`, which takes
`%{passes}` from `GUIDED_PASSES_TO_INDEPENDENT`. Each note says the junior
level starts Guided, that Guided work doesn't count toward the level, how
many passes in a row move it to Independent, and that a section practicing
a concept due for review is Independent. Pattern and Architecture joined
System Design and Debugging in CG-03.3 slice D.

Code Review joined in CG-03.4 slice D, but its variant slot holds the
review type, so its choice is a second select with its own keys:
`exercise_mix.support_label.code_review` and
`exercise_mix.support_note.code_review`. Its note also names the one type
that is always done on your own, Bug Hunt. Multi-file review and PR Review
left that list when CG-03.4 slice E3 offered them Guided. Since then the
note and `code_review_guided` say step 1 asks "whether and where something
is wrong", since a PR Review may be acceptable and have no problem to find.
Its `sections.code_review_guided` and `_independent` entries name the
select's options; Add doesn't list them. `sections.guided_steps.held_note`
tells the learner that the next steps appear once step 1 has an answer.
