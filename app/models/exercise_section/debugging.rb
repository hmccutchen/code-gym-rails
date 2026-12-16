# Design notes: docs/code-notes/app/models/exercise_section/debugging.md
class ExerciseSection::Debugging < ExerciseSection
  extend ExerciseSection::SupportModes
  extend StructuredAnswer::Kind

  ANSWER_KEY_FIELD = "answer_key".freeze
  CAUSE_COUNT = (1..2).freeze
  CHAIN_COUNT = (2..5).freeze
  ALTERNATIVE_COUNT = (1..3).freeze
  OBSERVATION_COUNT = (1..3).freeze
  KEY_LIST_COUNTS = { "causes" => CAUSE_COUNT, "causal_chain" => CHAIN_COUNT, "alternatives" => ALTERNATIVE_COUNT,
                      "discriminating_observations" => OBSERVATION_COUNT }.freeze
  KEY_LISTS = KEY_LIST_COUNTS.keys.freeze
  MAX_SHORT_TEXT_LENGTH = 240
  MAX_EVIDENCE_LENGTH = 800

  RUNG_GUIDANCE = {
    "junior" => "Name a few likely causes, say what to check first and why, and read one new piece of evidence correctly.",
    "mid_level" => "Also rule causes out with the evidence, explain the causal chain from the cause to the symptom, and propose a fix with a way to verify it.",
    "senior" => "Also reason about interacting causes, timing and load, and say what would confirm the diagnosis before acting on it.",
    "principal_engineer" => "Also weigh the wider blast radius, how to contain the problem while it is diagnosed, and what would stop it recurring across systems."
  }.freeze

  def self.family = ExerciseSection::Families::DEBUGGING

  class << self
    def vocabulary_key = :debugging

    def addition_variants = support_variants

    def standing_variants = support_variants

    def answer_key_fields = [ ANSWER_KEY_FIELD ]

    def improved_code? = false

    def concept_shown_before_submission?(_section) = false

    def glossary_shown_before_submission? = false

    def reference_opens_before_answer?(_section) = false

    def ships_unjudged?(_section) = false

    def judge_variant(_section) = Judgment

    def finding_host?(_plan, files:) = true

    def finding_artifact?(section) = section[Stages::SYMPTOM_FIELD].is_a?(String)

    def immediate_finding? = false

    def finding_judge_note
      "This exercise shows only its first stage, and stage 1 is meant to be underdetermined: later evidence, not shown here, " \
        "settles the cause. Do not reject it because the symptom alone cannot prove a cause. Judge whether investigating " \
        "this symptom needs a listed mechanism. More than one listed mechanism may be plausible from the symptom; that is " \
        "intended. Name the mechanism the symptom's details favour, and reject for a tie only when nothing in the symptom favours one."
    end

    def judge_task = "Work from the symptom to its cause, one stage of evidence at a time."

    def answer_partial = "responses/answers/debugging"

    def stage_count(section) = Stages.count(section)

    def open_stage(section, frozen_count) = Stages.open_stage(section, frozen_count)

    def visible(section, through:, answer: nil) = Stages.visible(section, through: through)

    def with_frozen_stages(section_data, stages)
      section_data.is_a?(Hash) && stages.any? ? section_data.merge(Stages::FROZEN_FIELD => stages) : section_data
    end

    def scaffold_labels(section_data)
      Guided.labels(section_data, Stages.open_stage(section_data, Stages.frozen_answers(section_data).size))
    end

    def label_lines(section_data) = Guided.all_labels(section_data)

    def answered?(value, section_data = nil)
      super || Stages.frozen_answers(section_data).any? { |answer| substantive_answer(answer, section_data).present? }
    end

    def answer_for(value, section_data = nil)
      return unless answered?(value, section_data)

      [ *Stages.frozen_answers(section_data), value.to_s ].each_with_index.filter_map do |answer, index|
        "Stage #{index + 1}: #{answer.strip}" if substantive_answer(answer, section_data).present?
      end.join("\n\n")
    end

    def prompt_context(section)
      return unless section.is_a?(Hash)

      symptom = section[Stages::SYMPTOM_FIELD]
      revealed = Stages.revealed(section).map do |stage|
        [ "Stage #{stage["number"]} evidence:\n#{stage["evidence"]}\nStage #{stage["number"]} question: #{stage["prompt"]}",
          *hint_line(section, stage["number"]) ].join("\n")
      end
      [ ("Symptom:\n#{symptom}" if symptom.is_a?(String) && symptom.present?), *hint_line(section, 1), *revealed ].join("\n").presence
    end

    def generation_guidance(vocabulary:, support_mode: nil, **)
      Generation.guidance(vocabulary: vocabulary, support_mode: support_mode)
    end

    def schema_fragment(support_mode: nil, **) = Generation.schema_fragment(support_mode: support_mode)

    def refusal_codes = %w[symptom_unusable stages_unusable answer_key_incomplete]

    def reject_unusable!(section, support_mode: nil, **)
      refuse!("symptom_unusable", "Debugging needs a usable symptom") unless PlantedKey.text_within?(section[Stages::SYMPTOM_FIELD], MAX_EVIDENCE_LENGTH)
      key = section[ANSWER_KEY_FIELD]
      unless usable_stages?(key) && Stages::COUNT.cover?(Stages.count(section)) && hints_usable?(section, support_mode)
        refuse!("stages_unusable", "Debugging needs a stage 1 question and #{Stages::HIDDEN_COUNT.min}-#{Stages::HIDDEN_COUNT.max} usable later stages, " \
                                   "each with a usable hint when Guided")
      end
      return if key_lists_usable?(key)

      refuse!("answer_key_incomplete", "Debugging answer key lacks usable causes, chain, alternatives or observations")
    end

    def arrange!(section, support_mode: nil, **)
      key = section[ANSWER_KEY_FIELD]
      stages = key[Stages::KEY_FIELD].map do |stage|
        { "evidence" => stage["evidence"].strip, "prompt" => stage["prompt"].strip }.merge(Guided.stage_hint(stage, support_mode))
      end
      Guided.arrange_stage_one_hint!(section, support_mode)
      section[Stages::SYMPTOM_FIELD] = section[Stages::SYMPTOM_FIELD].strip
      section.delete(Stages::FROZEN_FIELD)
      section.delete(Stages::REVEALED_FIELD)
      section[ANSWER_KEY_FIELD] = { Stages::KEY_FIELD => stages }.merge(KEY_LISTS.index_with { |field| key[field].map(&:strip) })
    end

    def review_context(section:, answer:, rating:)
      [
        "Debugging (#{section["title"]}): #{section["scenario"]}",
        "Symptom: #{section[Stages::SYMPTOM_FIELD]}",
        "Support: #{Guided.on?(section) ? 'Guided' : 'Independent'}",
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

    def hints_usable?(section, support_mode)
      !Guided.mode?(support_mode) || Guided.hints_usable?(section, section.dig(ANSWER_KEY_FIELD, Stages::KEY_FIELD))
    end

    def hint_line(visible_section, number)
      hint = Stages.hint(visible_section, number)
      "Stage #{number} hint: #{hint}" if hint
    end

    def usable_stages?(key)
      stages = key.is_a?(Hash) ? key[Stages::KEY_FIELD] : nil
      stages.is_a?(Array) && Stages::HIDDEN_COUNT.cover?(stages.size) && stages.all? do |stage|
        stage.is_a?(Hash) && PlantedKey.text_within?(stage["evidence"], MAX_EVIDENCE_LENGTH) && PlantedKey.text_within?(stage["prompt"], MAX_SHORT_TEXT_LENGTH)
      end
    end

    def key_lists_usable?(key)
      KEY_LIST_COUNTS.all? do |field, count|
        items = key[field]
        items.is_a?(Array) && count.cover?(items.size) && items.all? { |item| PlantedKey.text_within?(item, MAX_SHORT_TEXT_LENGTH) }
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
