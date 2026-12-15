# app/models/daily_kind_swap/picker.rb

The facts behind one daily card's swap control: the current kind, one option per
kind with its state, semantic marks and consequences, the future-preference state, the
first-time hint, and the version a save must post.

## Cards are matched by membership

`.for_day` keys pickers by the card's kind, taken from the day's recorded pair
(`DailyExercise#daily_kinds`) and filtered by `active_section_keys`. Matching
by position would move a control onto a rotating card when the judge drops a
daily section, so a dropped daily section simply has no control. The place's
kind is then read from the user's current pair, since a swap made after the
set was planned changes future recommendations and not this set.

## The card's kind and the stored kind

A swap changes future preferences, so after one the card on screen (the row's
recorded kind) and the place's stored kind differ. The trigger's label names
the card ("Swap Code Review for another kind"), and a line under the title
row says which regular preference is now stored (shown unless
`card_shows_current?`).

`DailyKindsHelper` builds that line and the paused/unpaused future-preference
copy from the picker's captured facts. It translates the semantic option marks
and consequence facts too. The picker does no localization, and the helper
does not query account or exercise state.

## Badges

`marks_for(kind, refusal)` gives each option semantic marks. The helper renders
their badges in the same order:

- the place's stored kind gets "Now" when the card shows it, and "Regular preference" when a swap has already changed this place;
- the card's own kind gets "In today's set" when it is not the stored kind;
- the other daily kind gets "Already regular", from its `already_daily`
  refusal.

An option can carry two badges: after swaps that move the card's kind to the
other place, that kind is both in today's set here and already a regular preference there.
Section 7 of the spec lists both badges, and #421 showed both facts, so
neither is dropped. `accent_mark?` is true only for the "Now" badge, the one
the view draws in the accent colour.

## Every state comes from `DailyKindSwap`

An option's state is `DailyKindSwap#refusal` for that kind with no version:
`unchanged` is "Now", any other reason disables it, and no reason makes it
available. A disabled option keeps the kind's short line, and
`already_daily` is shown by its badge. The only refusal an option can meet
is `already_daily`, since the picker passes a valid place and a registered
kind, so the option carries no refusal sentence. The picker restates no pair
rule.

## The place's own kind is always "Now"

The picker reads its pair from `DailyKinds.pair` and `DailyKindSwap` reads
the same normalized stored kinds, and `.for_day` builds a picker only for a
place inside the pair. Asking about the place's own kind is therefore always
`unchanged`, so every picker lists every kind with exactly one "Now". The
picker spec pins this across odd stored values. The ended free trial was the
one refusal that applied to the whole account; with it gone, the picker has
no closed state.

## The hint

It shows on the first delivered daily card only, while the set is
unsubmitted, the account has no swap events, and fewer than
`HINT_UNTIL_SUBMITTED_DAYS` days are submitted. All three are reads the page
already makes possible, so nothing is stored to dismiss it.
