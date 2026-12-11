# app/models/exercise_section/families.rb

The five capability families (CG-01.15): Code Review, System Design,
Engineering Judgment, Implementation and Debugging. Add, Setup and Progress
group their choices under them so a learner can find a kind by the skill it
practices.

- **Display only.** A family is a heading on a page. Nothing stores one,
  posts one or reads one when planning, generating or grading a day, so
  regrouping a kind changes no history and no prompt. Each kind and variant
  answers `family` itself, as it answers every other per-kind question, and
  `ExerciseSection.family` raises for a kind that names none. A spec in
  `families_spec.rb` fails when a file the isolation specs scan, other than
  the section registry itself, names `Families`, `.family` or `.families`.
- **Why Bug Hunt is Debugging.** Bug Hunt is a Code Review mode in the
  generation pipeline, but the learner's task is to find why working-looking
  code misbehaves, which is the Debugging skill. It is the one variant whose
  family differs from its kind's, and it sits last under Debugging (owner
  decision D4, 2026-12-11). The Add sheet's helper
  (`ExerciseAdditionsHelper#addition_choices_by_family`) puts any choice whose
  family differs from its kind's last in its family, so "borrowed goes last"
  is decided there, not here.
- **Its own file.** `exercise_section.rb` is at its comment limit and close
  to its class length limit, and the family list and `.group` are about the
  menus rather than any one kind, so they live in this module.
- **Order.** `ALL` is the menu order, and `.group` keeps it, keeps input
  order inside a family and drops a family with no members. An item whose
  family is not in `ALL` raises, since it would otherwise vanish from a page.
- **Families of a bucket.** `.for_bucket` names the families of the offered
  kinds whose concepts record into a bucket, in `ALL` order, for Progress. It
  asks `ConceptBucket.records_into?` which kinds those are, so `ConceptBucket`,
  which planning and mastery read, names no family.

The full decision and the three page layouts are in
[Capability families](../../../../decisions/capability-families.md).
