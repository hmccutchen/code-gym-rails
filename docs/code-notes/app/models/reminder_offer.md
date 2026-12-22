# app/models/reminder_offer.rb and app/models/reminder_offer/readable.rb

The open learner reminders one new daily section may read, chosen by code
before the generation prompt is built. The full decision is
`docs/decisions/learner-notes.md`.

## `.for`

Takes values only: the reminders captured under the user lock, the final
plan, the day's language, the captured rungs and the resolved practice
adjustments (nil for an account outside protected practice). It returns nil
when nothing may be read, so a caller has one check for "leave the prompt as
it is".

`DayHosts` decides whether the section can tag a reminder's concept, with the
section's own rung, so the offer follows the vocabulary the prompt prints. It
also refuses a bug hunt, since that format is no planning host.

A new daily set has one section. A plan with more gets no offer, because a
reference would then need to say which section it belongs to.

## `Readable`

Holds the rules about what the section already has to do. A retention check
and a section with a finding source read nothing. The other limits are about
the two kinds that shape a task, a misconception and a concept: they need a
section with no assigned concept, or one assigned the same concept in the
same bucket at `normal` with no review gap. Everything else reads terms only.

A gap counts even when a locked level suppressed its adjustment and the
prompt leaves the gap out. The section still comes from a graded review, so
the reminder gives way to it.

Outside protected practice there is no adjustment to read, so
`DailyPlan::Result#assigned_objective?` stands in for an assigned concept and
the section's own due-check list for a retention check.

## `#used_in`

Filters the references the model says it used. It is the one rule for a
believable claim, and it runs twice: `ProblemSetIngest` applies it to the
drafted section, and `JudgedGeneration` to the delivered one, since a judge's
edit can take a term out of the prose.

A term counts only as a whole term in text the engineer reads, so the answer
key, the server stamps and the section's own concept tag are left out. The
caps are applied after the delivery check, so an unusable reference never
takes the place of a usable one.
