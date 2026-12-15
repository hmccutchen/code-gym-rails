# app/models/section_aids.rb

The decision behind this class is `docs/decisions/targeted-teaching.md`.

## The stored shape

```
{ "sections" => { "pattern" => { "hint" => true, "reference" => true, "duck_turns" => 2, "duck_cleared" => 1 } },
  "recorded" => true }
```

A draft holds only the page's aids, `hint` and `reference`. Submit adds the
Duck counts and `"recorded" => true`. A submitted row that still holds `{}`
has no record, which is why `recorded` is stored even when no section used
any help: without it the two cases would read alike.

The record lives on the response row, so Start over and regeneration, which
destroy that row and move the draft scope, start it empty. The decision doc's
"Known under-recording" paragraph lists this with the other accepted losses.

## Why the class is pure

`DailyResponse` is close to its `ClassLength` limit, and the rules here
(the allowlist, add-only merging, reading a malformed value) need no
database. `DailyResponse#merge_draft_aids` and `#record_aids_on_submit` pass
it the active sections and the Duck counts, and guard on
`submitted_at_in_database`, so nothing changes once a submit is stored.

## `.read`

A value that is not a hash, or whose `sections` is not a hash, reads as
unrecorded with no aid, so its result shows the not-recorded sentence instead
of claiming no help was used. A recorded snapshot with an empty `sections`
hash is valid: no help was used. An entry
inside a valid record keeps only the known keys with valid values. A stored
row never raises here, because the finding result page reads it.

## `#merge_draft`

Add-only: a later save that leaves an aid out keeps it, since the page sends
whatever it has seen open since it loaded, and a reload starts that list
empty. Only `CLIENT_AIDS` tokens for the active sections pass, so the page
can never post a Duck count; those are counted on the server.

## `#record`

Takes the plain numbers `DailyExercise#duck_use_by_section` read under the
submit lock, `{ "pattern" => { turns: 2, cleared: 1 } }` for every active
section. `DUCK_COUNTS` maps them to the stored keys, so this class alone names
`duck_turns` and `duck_cleared`, and a section whose turns and clears are both
zero gets no Duck entry. `duck_turns` counts user turns still stored and
`duck_cleared` counts clears that emptied turns, so the turns asked are a
lower bound and the finding result names no number.

`Section#no_help_recorded?` describes a completed normalized snapshot with no
recorded hint, reference or Duck use (including clears). Both suggestion help
counts and upward corroboration use this fact. It describes recorded in-app
assistance only; the offer predicate owns grading and window requirements.
