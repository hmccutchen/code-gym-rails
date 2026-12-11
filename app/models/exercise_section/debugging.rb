# Design notes: docs/code-notes/app/models/exercise_section/debugging.md
class ExerciseSection::Debugging < ExerciseSection
  extend ExerciseSection::Dormant
  extend ExerciseSection::SupportModes
  extend StructuredAnswer::Kind

  ANSWER_KEY_FIELD = "answer_key".freeze
  KEY_LISTS = %w[causes causal_chain alternatives discriminating_observations].freeze
  CAUSE_COUNT = (1..2).freeze
  CHAIN_COUNT = (2..5).freeze
  ALTERNATIVE_COUNT = (1..3).freeze
  OBSERVATION_COUNT = (1..3).freeze
  MAX_SHORT_TEXT_LENGTH = 240
  MAX_EVIDENCE_LENGTH = 800

  RUNG_GUIDANCE = {
    "junior" => "Name a few likely causes, say what to check first and why, and read one new piece of evidence correctly.",
    "mid_level" => "Also rule causes out with the evidence, explain the causal chain from the cause to the symptom, and propose a fix with a way to verify it.",
    "senior" => "Also reason about interacting causes, timing and load, and say what would confirm the diagnosis before acting on it.",
    "principal_engineer" => "Also weigh the wider blast radius, how to contain the problem while it is diagnosed, and what would stop it recurring across systems."
  }.freeze

  class << self
    def vocabulary_key = :debugging

    def answer_key_fields = [ ANSWER_KEY_FIELD ]

    def improved_code? = false

    def concept_shown_before_submission?(_section) = false

    def glossary_shown_before_submission? = false

    def reference_opens_before_answer? = false

    def ships_unjudged?(_section) = false

    def judge_variant(_section) = Judgment

    def judge_task = "Work from the symptom to its cause, one stage of evidence at a time."

    def answer_partial = "responses/answers/debugging"

    def stage_count(section) = Stages.count(section)

    def open_stage(section, frozen_count) = Stages.open_stage(section, frozen_count)

    def visible(section, through:) = Stages.visible(section, through: through)

    def with_frozen_stages(section_data, stages)
      section_data.is_a?(Hash) && stages.any? ? section_data.merge(Stages::FROZEN_FIELD => stages) : section_data
    end

    def answered?(value, section_data = nil)
      super || Stages.frozen_answers(section_data).any? { |answer| answer.strip.present? }
    end

    def answer_for(value, section_data = nil)
      return unless answered?(value, section_data)

      [ *Stages.frozen_answers(section_data), value.to_s ].each_with_index.filter_map do |answer, index|
        "Stage #{index + 1}: #{answer.strip}" if answer.strip.present?
      end.join("\n\n")
    end

    def context(section)
      return unless section.is_a?(Hash)

      symptom = section[Stages::SYMPTOM_FIELD]
      revealed = Stages.revealed(section).map do |stage|
        "Stage #{stage["number"]} evidence:\n#{stage["evidence"]}\nStage #{stage["number"]} question: #{stage["prompt"]}"
      end
      [ ("Symptom:\n#{symptom}" if symptom.is_a?(String) && symptom.present?), *revealed ].join("\n").presence
    end

    def generation_guidance(vocabulary:, support_mode: nil, **)
      refuse_guided!(support_mode)
      Generation.guidance(vocabulary: vocabulary)
    end

    def schema_fragment(support_mode: nil, **)
      refuse_guided!(support_mode)
      Generation.schema_fragment
    end

    def refusal_codes = %w[symptom_unusable stages_unusable answer_key_incomplete]

    def reject_unusable!(section, **)
      refuse!("symptom_unusable", "Debugging needs a usable symptom") unless bounded?(section[Stages::SYMPTOM_FIELD], MAX_EVIDENCE_LENGTH)
      key = section[ANSWER_KEY_FIELD]
      unless usable_stages?(key) && Stages::COUNT.cover?(Stages.count(section))
        refuse!("stages_unusable", "Debugging needs a stage 1 question and #{Stages::HIDDEN_COUNT.min}-#{Stages::HIDDEN_COUNT.max} usable later stages")
      end
      return if key_lists_usable?(key)

      refuse!("answer_key_incomplete", "Debugging answer key lacks usable causes, chain, alternatives or observations")
    end

    def arrange!(section)
      key = section[ANSWER_KEY_FIELD]
      stages = key[Stages::KEY_FIELD].map { |stage| { "evidence" => stage["evidence"].strip, "prompt" => stage["prompt"].strip } }
      section[Stages::SYMPTOM_FIELD] = section[Stages::SYMPTOM_FIELD].strip
      section.delete(Stages::FROZEN_FIELD)
      section.delete(Stages::REVEALED_FIELD)
      section[ANSWER_KEY_FIELD] = { Stages::KEY_FIELD => stages }.merge(KEY_LISTS.index_with { |field| key[field].map(&:strip) })
    end

    def review_context(section:, answer:, rating:)
      [
        "Debugging (#{section["title"]}): #{section["scenario"]}",
        "Symptom: #{section[Stages::SYMPTOM_FIELD]}",
        key_lines(section),
        *stage_lines(section),
        "Their self-rating: #{rating.presence || '(none given)'}"
      ].join("\n")
    end

    def grading_note(section:, answer:)
      "Main point: an investigation that moves from the symptom toward its cause, using at each stage only the evidence that " \
        "stage showed.\nEssential pieces: judge each stage only on the evidence visible when it was answered, and never mark a " \
        "stage down for not knowing evidence revealed later. Credit a discriminating observation that comes with its " \
        "explanation, a sensible elimination of other causes, and any other valid investigation, including one the key does " \
        "not list. When the evidence they had was incomplete, a qualified diagnosis (the likely cause and what would confirm " \
        "it) is full credit. Never reward a guessed cause: naming the real cause before the evidence supports it, with no " \
        "reasoning from what they could see, earns nothing. A stage they never reached is ungraded and never counts against " \
        "them. Once they reach the last stage, it should propose a fix and say how to verify it."
    end

    private

    def refuse_guided!(support_mode)
      raise ArgumentError, "Guided Debugging is not offered yet" if support_mode == ExerciseSection::SupportModes::GUIDED
    end

    def bounded?(value, max) = usable_text?(value) && value.strip.length <= max

    def usable_stages?(key)
      stages = key.is_a?(Hash) ? key[Stages::KEY_FIELD] : nil
      stages.is_a?(Array) && Stages::HIDDEN_COUNT.cover?(stages.size) && stages.all? do |stage|
        stage.is_a?(Hash) && bounded?(stage["evidence"], MAX_EVIDENCE_LENGTH) && bounded?(stage["prompt"], MAX_SHORT_TEXT_LENGTH)
      end
    end

    def key_lists_usable?(key)
      counts = { "causes" => CAUSE_COUNT, "causal_chain" => CHAIN_COUNT, "alternatives" => ALTERNATIVE_COUNT,
                 "discriminating_observations" => OBSERVATION_COUNT }
      counts.all? do |field, count|
        items = key[field]
        items.is_a?(Array) && count.cover?(items.size) && items.all? { |item| bounded?(item, MAX_SHORT_TEXT_LENGTH) }
      end
    end

    def key_lines(section)
      key = section[ANSWER_KEY_FIELD].is_a?(Hash) ? section[ANSWER_KEY_FIELD] : {}
      lists = KEY_LISTS.map { |field| "#{field.humanize}: #{Array(key[field]).join('; ')}" }
      "Private key (hidden from the engineer; known here only for grading):\n#{lists.join("\n")}"
    end

    def stage_lines(section)
      frozen = Stages.frozen_answers(section)
      Stages.all(section).map do |stage|
        heading = "Stage #{stage.number}"
        next "#{heading}: never reached. Ungraded: do not grade it or count it against them." if stage.number > frozen.size

        shown = stage.number == 1 ? "the symptom" : "the symptom, the evidence of every stage before it, and: #{stage.evidence}"
        "#{heading}\nEvidence visible when answered: #{shown}\nQuestion: #{stage.prompt}\n" \
          "#{UserText.labelled('Frozen answer:', frozen.fetch(stage.number - 1))}"
      end
    end
  end
end
