# app/views/api_keys/edit.html.erb

## Card order

The page opens with Connection for keys, exercise language and Save.
AI models follows for an account with a model catalog connection or a
stored explicit choice. Your day holds the time zone and Track. Exercise
mix and Display are `details.card` disclosures. The legacy provider
selector appears in Provider defaults mode. The Connection heading carries a "Tap Save to apply" tag
(`.card-heading` and `.card-tag`). Track has its own inline preview with
explicit Apply and Cancel. AI models has a separate form with a default
select, collapsed overrides, and a deliberate reset. Catalog refresh forms
sit outside it. The helper's note describes the choices and availability.

The optional Training focus disclosure has its own save. Opening it shows
the stored preference. A learner with a custom legacy list sees the
existing values and can choose a replacement or explicitly clear them.

## The language select after a refused save

The select shows `chosen_language`, the controller's helper, which is the
posted language when the form is re-rendered and the stored one otherwise.
A key the provider rejected re-renders this page without saving anything,
and the person's language choice should still be there when they correct
the key. The key field stays empty, since a key is never echoed.

## The message at the key field

When a save is refused because of the key (a rejection, an unrecognized
format, the save limit, or no key at all), the controller sets
`@key_error`, and the sentence is shown twice: in the page alert at the
top, as every failure on this page is, and again directly above the key
field (`#api-key-error`, the same `flash alert` classes). At phone width
the field sits about 1,200 px below the top alert when the key guide is
showing, so the top alert alone left the person to scroll and hunt for the
field and for "Save without checking". The two copies are never on one
phone screen.

On that render the field carries `autofocus`, which moves focus to it and
makes the browser scroll it into view with no script, as the login code
form does. It is `aria-invalid` and `aria-describedby` the copy beside it,
not the top alert, so a screen reader hears the sentence once with the
field. A fresh Setup page has none of the three attributes. In a 390 by 844
viewport the first screen after a rejection shows the sentence, the field,
Save and the "save it without checking" line; the second button's top edge
is at the bottom of the screen.

## "Save without checking"

Rendered only when the controller set `@offer_unchecked_save`, which it
does on the render that follows a rejected key. It sits after Save inside
the same form, so the key field, the provider choice and the language go
with either button, and Save stays the form's default submit. Its value is
`ApiKeysController::SKIP_CHECK`, so the view and the strict read cannot
disagree. `.unchecked-save` (`pages/settings.css`) gives the note and the
full-width ghost button a gap below Save; the two buttons stack, as the
secondary actions on Account do, so nothing sits side by side at phone
width.

## Saved keys

`api_keys/_saved_keys` renders after the form, inside the Connection card
and only for an account with a stored key. Its notes are in
`docs/code-notes/app/views/api_keys/_saved_keys.html.md`.

## Muted paragraphs: `:where(...) p:not(.card-note)`

The disclosures still hold paragraphs written as bare `<p>` that need the old
muted colour and bottom margin. The page rule that gives them that is
`:where(#exercise-mix, #display-preferences) p:not(.card-note)`. `:where()`
makes the two ids add no weight, so the rule counts as one class (the
`:not()` takes its argument's weight) plus one element: (0,1,1). That is
exactly the weight of the `.setup-wrap p` rule it replaced, and it sits in
the same place in the page's rules, now at the top of `pages/settings.css`.
A `.card-note` paragraph is excluded and is left to `phone_cards.css`. Because the weight and the position match, every
paragraph the rule matches resolves as it did before the change. That
includes the `.mix-note` shorthand `margin: .5rem 0 1rem`, which gives up its
bottom margin to the rule's 2rem as it always did. A computed-style dump of
both disclosures confirmed it.

## `settings-fields`

Both disclosures used to be `.form-field`, and three page rules (label, text
input, checkbox and radio) were scoped to that class. Moving the disclosures
onto `.card` took `form-field` off them, so each rule is now
`:is(.form-field, .settings-fields) ...`, and both disclosures carry
`settings-fields`. `:is()` takes its argument's highest specificity, which
equals the old class selector's, so every rule keeps the specificity it had.
Three things are excluded from the label and input rules:

- The switch row and the switch, each in a `:not(:where(...))` that adds no
  specificity, so the level suggestions switch is not styled as a field label
  or input.
- `.mix-level` and the radios inside it, the same way, so a difficulty row
  keeps the layout `_difficulty_controls` gives it instead of the block label
  and the auto-width radio margin.
- `[type="range"]`, as a third entry in the attribute list of the input
  rules' `:not([type="checkbox"], [type="radio"], [type="range"])`, so the
  slider takes its size from `phone_cards.css` instead of the text-input box
  (full width, padding, border, monospace).

Each class exclusion has its own `:not(:where(...))` because the style guard
(`spec/views/own_styles_spec.rb`) splits a selector at every comma, so a list
inside one `:not()` would read as two selectors. It treats a class named only
inside `:not()` as left alone, not styled.

The class stays after the exclusions. The label rule still styles Display's
option labels, and the text-input rule still styles every other input in the
disclosures, so removing `settings-fields` would change them. It goes only
when those fields move onto the card styles.

## Notes and groups

A note under a control is `.card-note`, which `phone_cards.css` owns. The old
page-wide `.hint` rule is now `:where(.phone-page .mix-note) .hint`, so only
the guide text inside a `.mix-note` keeps that size and colour. `:where()`
keeps the rule at one class of weight, so `.key-guide > * + *` still sets the
guide's spacing. The rule lives in the layout's style, beside the
`details.kind-about` rules, and not in this page's style: the key guide
carries `.hint` from its own partial, and the own-styles guard refuses a
class the page's own markup lacks. Every other note takes its look
from `.card-note` and sets only its spacing, so two rules no longer give the
same muted text.

Each group's kind rows sit in a `.mix-kinds` wrapper, which the desktop grid
lays out two across. The grid goes on the wrapper, not the fieldset, because a
`fieldset` as a grid container has a history of browser bugs. The Exercise mix
controller finds rows by their target, never as a fieldset's children, so the
wrapper changes nothing it reads.

A `.mix-group` is a fieldset with no box. Boxes inside a card made every kind
look like a card of its own, with three borders and two paddings between the
card edge and a control, which cost width at 320px. A divider above each group
after the first (`.mix-group + .mix-group`) separates the groups instead.
`min-width: 0` overrides the browser's default fieldset width, which would
otherwise stop a long label from wrapping.

## Partials' styles

The page and its partials keep their rules in one sheet,
`pages/settings.css` (`docs/decisions/page-stylesheets.md`): the page's own
rules first, then `api_keys/_key_guide`'s spacing,
`api_keys/_difficulty_controls`'s fieldset, lock, coverage line and
suggestion outline, and `api_keys/_display_preferences`'s groups and hints,
in the order their `<style>` blocks used to render.
`.mix-row .kind-about`, which places the
shared `responses/_kind_about` disclosure across a mix row, sits in the
layout beside the other `details.kind-about` rules, since that partial also
renders on the answer form.

Each partial's rules come after the page's own in that sheet, so a moved rule
still wins a tie in specificity it won before: `.mix-difficulty label` and
`.display-group label` over the settings label rule, `.mix-difficulty legend`
over `.mix-group legend`, and `.key-guide > * + *` and `.mix-coverage` over
`.hint`. `spec/system/settings_partial_styles_spec.rb` measures each result.
The key guide shows only to an account with no key and no sets, so the page
snapshot, taken for an account with a key, doesn't carry the guide.

## Where save feedback appears

- The level suggestions switch and the Account nudges switch say "Saved" on a
  status line under the switch (`save_switch_controller`).
- The time zone, exercise mix and Display controls say nothing when a save
  works. A failure shows in the fixed `#save-status` banner.
- Track selection shows loading, unsaved consequences or an error inline.
  Apply and Cancel are explicit; Refresh preview can recover a lost successful
  reply. The consequence partial is server-rendered, and Apply stays disabled
  while loading, on failure or when the proposed track is already saved.
- Save, the provider choice and the language redirect with a flash
  notice, because they go through a full form post.

## Saved time zones

The time zone select keeps its existing US choices and appends the saved zone
under its own name when it is absent from that list. `User` already validates
saved zones against Rails, including browser-detected IANA names. Both the
select and its visible value row read the same options, so a saved
`Europe/London` appears as itself rather than "Detect automatically". A blank
saved zone still shows the automatic choice; timezone resolution is unchanged.

## Tap target sizes

The control a finger lands on is the label or the control itself, so each has
a minimum height. The rules sit with the markup that needs them:

- Difficulty options are `label.mix-level` rows, at least 48px tall, in
  `api_keys/_difficulty_controls`.
- The skip and lock switches are `.switch-row`s, at least 48px, in
  `phone_cards.css`.
- The weight slider is 44px tall with a 28px thumb, in `phone_cards.css`.
- An About summary is 44px, in the layout's style
  (`#exercise-mix .kind-about > summary`), beside the other `kind-about`
  rules, because neither the page nor the difficulty partial carries that
  class.
- Display's option labels are 44px, in `api_keys/_display_preferences`.

48px is the size the other cards use for a row. The About summary and the
slider are secondary controls, so they stay at 44px, shorter than a switch
row; 44px is still above the WCAG 2.5.8 minimum of 24px.

## The regular group and the family groups

`ApiKeysHelper` resolves the regular pair once for the layout data, regular
rows and optional family groups. It delegates grouping to
`ExerciseSection::Families` and reads weight stops and exclusions through
`KindPreferences`, including its default for missing or invalid weights.
The template renders those answers with the existing control markup.

The regular kinds (`DailyKinds.for`) share one group of recommendation
preferences. Each new session starts with one exercise, so membership never
promises that a kind appears every day. The other groups hold the kinds
`ExerciseSection.rotatable` gives for that pair, filed by capability family.
Existing difficulty, frequency
and exclusion controls keep their registered-kind rules.

Setup no longer renders daily-count controls. Historical count values and
stored extra kinds remain untouched, while the current regular pair and
eligible kinds determine the controls shown. No replacement count setting
is introduced.

## Family groups

Below the regular group, each capability family that holds an eligible
optional kind gets one `fieldset.mix-group`, in `ExerciseSection::Families`
order, with the family's name (`section_families.<family>`) as its legend.
The kinds are the same ones `ExerciseSection.rotatable` gives for the
regular pair, as the `User` validations use, kept in registry order within a
family. A family with no eligible kind gets no group. The grouping is for
reading only: the planner still compares candidates across the slot roster,
so each eligible optional kind has a frequency control, and a group says
nothing about where in a day its kinds appear. Skip may cover every kind in
a group, so no row locks its Skip box. Each row's markup is the same in every
group, so `exercise_mix_controller` finds its targets by kind, not by group.

## How often, and how hard

Each row asks two separate questions, and each gets its own labelled
fieldset. An optional row has "How often" (the weight slider and Skip) and
"How hard" (the difficulty target and lock); a regular-preference row
has only "How hard".
The two intro notes use the same two names, so a reader can match the text
to the controls. The kind's name heads the row above both fieldsets, and each
fieldset's accessible name is the kind's name plus its legend. The How often
fieldset holds its slider, stop and Skip in a `.mix-frequency-controls`
wrapper, which carries the grid, for the fieldset reason below.

Every group after the regular preferences is named by its family, never by
a place in the day. These groups describe the preference controls, not a
required number or position of exercises in a session.

## Where the behavior lives

This page carries no script. Its controls are wired by three Stimulus
controllers, each with a note of its own:

- `profile_preferences_controller` — the time zone and Skill level controls,
  and the skill-level labels inside the difficulty fieldsets.
- `exercise_mix_controller` — the sliders, exclusions, difficulty radios,
  locks, the preferences version and the ladder-preparation button.
- `display_preferences_controller` — the Display disclosure, rendered by
  `api_keys/_display_preferences`.

The exercise-mix controller's element is the `#exercise-mix` disclosure, so
`api_keys/_difficulty_controls` carries that controller's targets and actions
even though it is also rendered for the regular and family groups.
