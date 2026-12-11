# Design notes: docs/code-notes/app/models/exercise_section/debugging/generation.md
module ExerciseSection::Debugging::Generation
  Debugging = ExerciseSection::Debugging
  Stages = Debugging::Stages
  Guided = Debugging::Guided

  def self.guidance(vocabulary:, support_mode: nil)
    [ independent_guidance(vocabulary), (guided_guidance if Guided.mode?(support_mode)) ].compact.join("\n")
  end

  def self.independent_guidance(vocabulary)
    <<~GUIDANCE.chomp
      - The "debugging" section is a SYMPTOM-FIRST DEBUGGING case in #{range(Stages::COUNT)} stages, not a coding task. The engineer works from a symptom toward its cause, and each later stage shows new evidence only after they answer the stage before it.
      - Write a short realistic scenario (2-4 sentences) and a "symptom": what was observed, such as a behavior, a failing test, an error or a log excerpt, with real values. The "question" is the stage 1 question: ask for the likely causes and the first useful thing to check.
      - Nothing the engineer sees first (title, scenario, symptom, question, teaching_note) may name the cause or point straight at it. At least two causes must fit the symptom alone.
      - "answer_key" is HIDDEN until each stage is reached. "stages" lists the later stages in order (#{range(Stages::HIDDEN_COUNT)} of them). Each has "evidence" (what an investigation would turn up next, with real values) and "prompt" (what to do with it). Stage 2 asks the engineer to interpret the new evidence and narrow down; the last stage asks for a diagnosis or a qualified one, a fix and how to verify it.
      - Reveal evidence in an order that narrows the case: each stage rules something out, and the evidence that decides the cause never comes before stage 2.
      - "causes" names the real cause (#{range(Debugging::CAUSE_COUNT)} entries when two causes act together). "causal_chain" traces it to the symptom in #{range(Debugging::CHAIN_COUNT)} steps. "alternatives" lists #{range(Debugging::ALTERNATIVE_COUNT)} causes a reasonable engineer would suspect from the symptom, each with the evidence that rules it out. "discriminating_observations" lists #{range(Debugging::OBSERVATION_COUNT)} observations that tell the real cause from the alternatives.
      - Ask only for the reasoning the level calls for.
      - Choose the debugging concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
    GUIDANCE
  end

  def self.guided_guidance
    "- This case is GUIDED: the page asks the engineer fixed questions at each stage, so write the case exactly as you would " \
      "otherwise and add one \"hint\" per stage: the top-level \"hint\" goes with stage 1, and each entry in \"stages\" has its own. " \
      "A hint says how to investigate at that stage, such as which record, clock or count to look at, and never names the cause " \
      "or points straight at it. Each hint is at most #{Guided::MAX_HINT_LENGTH} characters."
  end

  def self.schema_fragment(support_mode: nil)
    guided = Guided.mode?(support_mode)
    stage_one_hint = guided ? %(\n    "hint": "string — stage 1 only: how to investigate, never the cause",) : ""
    stage_hint = guided ? %(, "hint": "string — how to investigate this stage's evidence, never the cause") : ""
    <<~SCHEMA.chomp
      "debugging": {
          "title":    "string — short name for the case, never the cause",
          "scenario": "string — 2-4 sentences: the system and what it does",
          "symptom":  "string — what was observed: a behavior, failing test, error or log, with real values",
          "question": "string — the stage 1 question: likely causes and the first thing to check",
          "teaching_note": "string — 1-2 sentence hint toward HOW to investigate, never the cause",#{stage_one_hint}
          "concept": "string — exactly one concept from the debugging vocabulary",
          "answer_key": {
            "stages": [{ "evidence": "string — what the next investigation turns up", "prompt": "string — what to do with it"#{stage_hint} }],
            "causes": ["string — the real cause"],
            "causal_chain": ["string — one step from the cause toward the symptom"],
            "alternatives": ["string — a plausible other cause, and the evidence that rules it out"],
            "discriminating_observations": ["string — an observation that tells the real cause from the alternatives"]
          }
        }
    SCHEMA
  end

  def self.range(count) = "#{count.min}-#{count.max}"
  private_class_method :independent_guidance, :guided_guidance, :range
end
