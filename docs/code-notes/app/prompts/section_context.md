# `SectionContext`

Moved out of `AiService` (#451), where it was `#duck_section_context`. The duck and the difficulty assessment both describe a section with it. It shows only public fields, so answer-key fields never reach either prompt; `section_context_spec` renders every fake section, as written and as stored, with and without its answer keys and expects the same text.

Lines that belong to one kind come from that kind's `.prompt_context` hook,
which `.render` asks of every kind in `ExerciseSection.all` order. The base
hook returns nil, so only System Design (its requirement and constraint
lists) and Debugging (the symptom and revealed stages) add anything. Each
hook reads only the fields its own kind writes, so it adds nothing to
another kind's section. The steps of a Guided section come once, after the
kind lines, from `ExerciseSection::GuidedSteps.context`, which reads the
public `parts` list and never a step's key. Code Review's snippet,
requirements and files, and Parsons' block order, are still called by name;
moving them behind the hook is left for a later change.

## `.parsons_blocks`

Stored blocks are already in the solved order, so positions come only from a
persisted scramble; without one the blocks are listed unordered. Each block
goes through `to_s` before sorting, because a provider can return non-strings
and sorting mixed types raises.

## `.scrambled_display_order`

The identity permutation means no scramble was persisted. Echoing it would
present the solution as the learner's order.
