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
