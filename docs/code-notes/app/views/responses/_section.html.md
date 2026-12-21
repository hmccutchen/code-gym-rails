# app/views/responses/_section.html.erb

The shared section card keeps its heading, native disclosure, server-rendered
status and existing concept/reference withholding. Unsubmitted practice uses
the kind name and optional title without an ordinal; submitted Today and
History retain numbered labels. The slot remains available for layout and
stored ordering, independently of the visible heading.

The concept reference opens on first exposure only when
`kind.reference_opens_before_answer?(data)` says so. The kind gets the
stored section, which every kind requires, so a Guided Architecture section
can start it closed while an Independent one opens it as before.

Rating buttons keep their pressed state and shared delegated action. Clicking
the selected draft rating clears it through the answer form controller;
submitted cards render no rating controls.

## Why a scheduled follow-up appears

The editable section can explain that the learner scheduled a follow-up from an earlier review. It uses a fixed translation for the matching section. Keeping this inside the card keeps the reason attached to its exercise when another section is added. The submitted review uses the existing finding result.

## The optional guide link

A kind with a hand-written reasoning guide (`LearnLessons.for_kind`) gets a
plain link to it under the About disclosure. An unsubmitted Guided section of
a kind a lesson lists in `guided_kinds:` gets the same link to that lesson,
except on a section practising a scheduled finding
(`SectionKindGuideHelper#section_guide_lesson`); the card computes
`scheduled` once for both that check and the follow-up line. The card asks
by kind key, not by naming a kind, so a new guide needs no change here. The link carries no
action and nothing records a visit, since reading the guide is optional.
