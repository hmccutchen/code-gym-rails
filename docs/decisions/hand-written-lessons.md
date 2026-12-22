# Hand-written lessons

`LearnLessons` holds lessons for concepts that
belong on the Learn tab but in no vocabulary, because a generated section
cannot test them. `reading_unfamiliar_code` is the first: moving through a
change and its callers across files is more than a short snippet can hold.
A lesson is static and hand-curated like `Glossary`, never sent to a
provider, and lives outside every `ConceptVocabulary::LANGUAGES` vocabulary, so it never
reaches generation, `ConceptMastery`, retention, drills or Progress. The
Learn index lists it inside the `ConceptGroup` it names, beside its
siblings, and `/learn/lessons/:lesson` renders it read-only.

**A reasoning guide is a lesson an exercise kind links to.** CG-01 adds a
hand-written guide for each new reasoning kind: `designing_from_requirements`
for System Design, and `debugging_from_symptoms` for Debugging (symptom to
hypotheses, the observation that separates them, a qualified diagnosis, a
verified fix; its worked example is an export that loses rows between its
batches). Each
has a mental model, a worked example unrelated to the exercises' own
scenarios, questions to ask yourself, common mistakes and a takeaway. It is
an ordinary `LearnLessons` entry with a `kinds:` list, so it is listed,
rendered, searched and checked like any other lesson. `LearnLessons.for_kind`
names the guide for a kind key, and the shared section card shows an
"Optional guide" link to it, before and after submission. Reading it is never
required: nothing records a visit, and no submit rule, grade or plan reads
it. A spec keeps each kind linked to at most one guide and every listed kind
registered. The worked example stays away from the fake provider's fixtures,
so a guide never reads as a hint for a section the learner may meet.

**A Guided Code Review section links the reading lesson (CG-07.4,
2026-12-21).** `reading_unfamiliar_code` lists `guided_kinds:
%w[code_review]`, and `LearnLessons.for_guided_kind` names it. The section
card shows the same "Optional guide: Reading unfamiliar code" link to the
whole lesson, with no `#read-in-passes` anchor, on an unsubmitted section
whose stored `support_mode` is Guided. That covers single-file, multi-file,
and both acceptable and flawed PR Review, with the same wording on each, so
the link never hints at whether the change has a problem. The lesson's
`kinds:` stays empty, so an Independent or submitted Code Review section
shows no link: the lesson is a starting aid for a learner who still follows
steps, not a guide for every review. A section practising a scheduled
finding never shows it (`FindingReviewEvidence.scheduled_section?`).
Planning never makes such a section Guided: a target makes the section
Independent (`DailyPlan::SupportMode.choose`), and no finding is planted on
an Add request. On a planned day the check changes nothing. The card keeps
it so a follow-up page carries no link to this lesson, whatever order
planning applies its rules in. The spoiler rule in
[Targeted teaching](targeted-teaching.md) bans only a finding's "Learn the
approach:" line. The System Design and Debugging guide links sit on every
card of their kind and still show on a follow-up.
Like the other guides, opening it records no help used, adds no step, and
nothing reads whether it was opened. A kind appears in at most one lesson's
`kinds:` or `guided_kinds:`, so a card shows at most one guide link.

**Hand-written Learn text meets the plain-language standard through a
spec.** Generated lessons get `PLAIN_LANGUAGE_STANDARD` through their
prompt; text written into code has no prompt.
`HandWrittenLearnText::MODULES` lists every module of static reader-facing
text (`Glossary`, `ConceptBookSources`' pointers, `LearnLessons`,
`SectionKindGuide`), each answering `.learn_text`, and
`spec/models/hand_written_learn_text_spec.rb` holds all of it to the
standard's checkable rules: the placeholder phrases, read from the standard
itself, no text whose every sentence opens with the same word, and no
exclamation point, which is stricter than the standard's "rare emphasis".
The rest of the standard needs a reader's judgment.
