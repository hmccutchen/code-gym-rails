# app/models/section_kind_settings.rb

## Why a value object

`User` used to hold seven validators, the version-bump condition and two
helpers for the section-kind preference columns (#435). They read only those
columns and their stored values, so they now live in this object, built from
plain hashes. `User` keeps one validation, `section_kind_settings_hold`, which
adds `#problems` to its errors, and its `before_save` asks `#changed?`
whether to bump `section_kind_preferences_version`. The specs build the object
from hashes and need no database.

`#problems` returns the same messages, in the same order, as the validators
did, so a person sees the same refusal.

## The rules run only on a changed field

`#problems` checks `section_kind_weights`, `excluded_section_kinds`,
`section_kind_levels`, `locked_section_kinds`, `daily_section_kinds` and
`section_kind_variants` only
when that column differs from its stored value (`#changed?`). If the rules
ran on every save, a kind retired from the registry would make every user who
names it unsavable, logins included.

## `#locks_without_levels`

This runs as a model validation because a CHECK constraint cannot run
subqueries. A lock that slips past it anyway is inert, because
`KindDifficulty#locked?` ignores a lock on a kind with no target.

## Skipping a whole group

Exclusions may cover every kind in an optional group, a multi-kind group
included. The emptied-slot check that refused that was retired on
2026-12-10 (`docs/decisions/daily-kinds.md`, last section): the regular kinds
always remain, so an automatic set never runs out of kinds to choose.

## `#keep_unrendered` and the rotatable-kind rules

The Exercise mix form posts only the controls it renders, and which those
are depends on the pair. Setup renders a weight and an exclude box for each
eligible kind in an optional slot, which is `ExerciseSection.rotatable`, and
difficulty controls for the daily kinds and every optional slot's kinds, which
is `ExerciseSection.pickable`; `spec/requests/setup_unrendered_preferences_spec.rb`
pins that the page renders exactly those. A daily kind has no weight row.
`ProfileUpdate#profile_attributes` passes every save through
`#keep_unrendered`, which merges back the stored weights and
exclusions for kinds outside `rotatable`, or outside the posted
`frequency_kinds` roster when the page sent one. A swap can therefore be
undone without losing a weight or Skip, and an unrelated save never deletes
them. Difficulty targets and locks need no merge: since the fourth slot stopped
emptying on 2026-12-10, `pickable` holds every kind for every pair, so Setup
renders difficulty controls for every kind and a save posts them all.
Only entries for kinds still in `ExerciseSection.keys` are kept, so a retired
kind's stored weight or Skip drops out on the next save that posts that field.
`#weight_problems` and `#exclusion_problems` check only the entries a save
adds or changes against the pair's rotatable kinds; a kept entry was valid when it
was stored and must not refuse an unrelated save.

## Historical counts

The current form and its validation use the normalized regular pair regardless
of the retained `daily_section_count`. Former third and fourth fixed choices
now have the ordinary optional controls. Their weights and exclusions can be
changed or cleared; `keep_unrendered` retains only controls the current pair
actually hides. Historical values remain stored for interpreting old sets.

## Standing types (`section_kind_variants`)

`section_kind_variants` maps a kind key to the standing type Setup saved,
such as `{"code_review" => "test_file"}`; an empty map is Automatic.
`#variant_problems` accepts only a key from that kind's
`.standing_variants`, so Bug Hunt and an unknown key are refused, and like
the weight check it looks only at the entries a save adds or changes.
`#keep_unrendered` merges back stored entries for kinds with no type
control (`ExerciseSection.type_control?`, which Setup's view asks too), so a save never drops a type Setup did not show.

## Standing support choices kept apart (`section_kind_support_modes`)

`section_kind_support_modes` maps a kind key to the Guided or Independent
mode Setup saved, such as `{"code_review" => "guided"}`, for a kind whose
variant slot already holds something else. Code Review is the only one:
its slot holds the review type, so its support choice can't share it
(CG-03.4, owner decision of 2026-12-16). `ExerciseSection.support_choice_apart?`
says which kinds these are, from the kind's own variants: it has support
variants and none of them is a standing variant. `#support_mode_problems`
accepts a mode only for such a kind and only a mode the kind offers
(`.support_mode?`), and like the other checks it looks only at the entries
a save adds or changes. The weight, variant and support-mode checks find
those entries through one private helper, `#changed_entries`. `ProfileUpdate` permits the field and
`PracticeGeneration::SETTINGS` captures it, but in slice B no Setup control
posts it: Code Review's Guided mode is dormant until slice D, which adds
the control. `PATCH /profile` still accepts and stores a Code Review mode
today; it changes no plan while `CodeReview.guided_offered?` is false, and
`setup_unrendered_preferences_spec` pins that it is accepted. A change bumps `section_kind_preferences_version` like any
other field here.

`.for` builds the object only from the columns the user row has loaded.
Railway starts web and worker together, and only web migrates, so a worker
that booted before a column's migration lacks that attribute until it
restarts, as happened with `users.section_kind_variants`. `User`'s `before_save` builds this
object on every save, so reading the column there would fail every user
save in that worker. Without the column the field is absent from both
sides and never counts as changed.
