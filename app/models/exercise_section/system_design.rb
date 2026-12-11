# Design notes: docs/code-notes/app/models/exercise_section/system_design.md
class ExerciseSection::SystemDesign < ExerciseSection
  extend ExerciseSection::SupportModes
  extend StructuredAnswer::Kind

  ANSWER_KEY_FIELD = "answer_key".freeze
  REQUIREMENTS_FIELD = "functional_requirements".freeze
  CONSTRAINTS_FIELD = "constraints".freeze
  REQUIREMENT_COUNT = (2..5).freeze
  CONSTRAINT_COUNT = (2..3).freeze
  KEY_DECISION_COUNT = (2..4).freeze
  MAX_SHORT_TEXT_LENGTH = 240
  JUNIOR_EXCLUDED_CONCEPTS = %w[load_growth migration_path consistency_requirements].freeze

  RUNG_GUIDANCE = {
    "junior" => "Break the system into a few parts, say what each part is responsible for, and show how they work together to meet the requirements.",
    "mid_level" => "Also define the interfaces between the parts, where state lives and which part owns it, and what happens when a part fails.",
    "senior" => "Also weigh constraints that pull against each other, such as reliability, consistency and growth in load, and justify the trade-offs the design makes.",
    "principal_engineer" => "Also account for effects across the wider system, a migration path from what exists today, and operational or organizational limits."
  }.freeze

  GUIDED_JUDGE_LINE = "Each choice step must offer one option that is defensible against the stated requirements and others a " \
    "reasonable engineer might pick that fit worse. Reject as reasoning_failure if an option is obviously wrong or absurd, or if " \
    "the steps add up to the whole design so the final synthesis needs no thought.".freeze
  INDEPENDENT_JUDGE_LINE = "The learner gets no breakdown of the design. Reject as reasoning_failure if anything they can see " \
    "names the parts to build, a data store, a queue, a pattern or an architecture.".freeze

  def self.family = ExerciseSection::Families::SYSTEM_DESIGN

  class << self
    def vocabulary_key = :system_design

    def written_part_limit(_section_data = nil) = Parts::MAX_WRITTEN_LENGTH

    def narrow_vocabulary(vocabulary, rung: nil)
      [ nil, "junior" ].include?(rung) ? vocabulary - JUNIOR_EXCLUDED_CONCEPTS : vocabulary
    end

    def addition_variants = support_variants

    def standing_variants = support_variants

    def improved_code? = false

    def finding_host?(_plan, files:) = true

    def finding_artifact?(section) = [ REQUIREMENTS_FIELD, CONSTRAINTS_FIELD ].all? { |field| section[field].is_a?(Array) }

    def finding_shape = { REQUIREMENTS_FIELD => [ "string" ], CONSTRAINTS_FIELD => [ "string" ], ANSWER_KEY_FIELD => { "reference_design" => "string" } }

    def answer_key_fields = [ ANSWER_KEY_FIELD ]

    def answer_partial = "responses/answers/system_design"

    def reference_opens_before_answer? = false

    def answer_in_words(value, section_data = nil)
      answer = answer_for(value, section_data)
      answer && (Parts.in_words(section_data, answer) || answer)
    end

    def generation_guidance(vocabulary:, support_mode: nil, **)
      Generation.guidance(vocabulary: vocabulary, support_mode: support_mode)
    end

    def schema_fragment(support_mode: nil, **) = Generation.schema_fragment(support_mode: support_mode)

    def refusal_codes = %w[requirements_unusable constraints_unusable parts_unusable parts_unexpected answer_key_incomplete]

    def reject_unusable!(section, support_mode: nil, **)
      refuse!("requirements_unusable", list_refusal(REQUIREMENTS_FIELD, REQUIREMENT_COUNT)) unless usable_list?(section[REQUIREMENTS_FIELD], REQUIREMENT_COUNT)
      refuse!("constraints_unusable", list_refusal(CONSTRAINTS_FIELD, CONSTRAINT_COUNT)) unless usable_list?(section[CONSTRAINTS_FIELD], CONSTRAINT_COUNT)
      reject_unusable_parts!(section, support_mode)
      return if section[ANSWER_KEY_FIELD].is_a?(Hash) && key_text?(section.dig(ANSWER_KEY_FIELD, "reference_design"))

      refuse!("answer_key_incomplete", "System design answer key has no usable reference_design")
    end

    def arrange!(section, **)
      keyed = Parts.arrange!(section, shuffle: ->(texts) { texts.shuffle })
      key = section[ANSWER_KEY_FIELD]
      decisions = PlantedKey.list(key["key_decisions"], max: KEY_DECISION_COUNT.max) { |decision| PlantedKey.text(decision) }
      section[ANSWER_KEY_FIELD] = { "reference_design" => key["reference_design"].strip, "key_decisions" => decisions }
        .merge(keyed ? { Parts::KEY_FIELD => keyed } : {})
    end

    def context(section)
      [ context_lists(section).presence, Parts.context(section) ].compact.join("\n").presence
    end

    def judge_task = "Design a small system that meets the stated requirements within the stated constraints."

    def judge_task_for(section)
      return judge_task unless ExerciseSection::SupportModes.guided?(section)

      "Answer each step of the design, choosing an option or writing a short answer, then describe the whole design in your own words."
    end

    def judge_guidance = judge_guidance_with(INDEPENDENT_JUDGE_LINE)

    def judge_guidance_for(section)
      ExerciseSection::SupportModes.guided?(section) ? judge_guidance_with(GUIDED_JUDGE_LINE) : judge_guidance
    end

    def review_context(section:, answer:, rating:)
      [
        "System design (#{section["title"]}): #{section["question"]}",
        "Scenario: #{section["scenario"]}",
        context_lists(section).presence,
        reference_lines(section),
        answer_lines(section, answer),
        "Their self-rating: #{rating.presence || '(none given)'}"
      ].compact.join("\n")
    end

    def grading_note(section:, answer:)
      "Main point: a design that meets the stated requirements within the stated constraints, at the depth the level asks for.\n" \
        "Essential pieces: every stated requirement is met by some part of the design, every stated constraint is addressed, and " \
        "what each part owns and how the parts interact is clear. The reference design is one viable design, shown only as an " \
        "illustration: a different design that meets the requirements and constraints with sound reasoning is not a miss, and " \
        "differing from the reference is never a miss. Never mark down anything the task and level did not ask for. " \
        "In a guided section, each keyed option is the sample design's choice, not the only right answer: a different choice " \
        "is a miss only when the chosen option fails a stated requirement or constraint. The synthesis must describe the " \
        "whole design in their own words."
    end

    private

    def usable_list?(items, count) = items.is_a?(Array) && count.cover?(items.size) && items.all? { |item| short_text?(item) }

    def short_text?(value) = bounded_text?(value, MAX_SHORT_TEXT_LENGTH)

    def key_text?(value) = bounded_text?(value, PlantedKey::MAX_LENGTH)

    def bounded_text?(value, max) = usable_text?(value) && value.strip.length <= max

    def list_refusal(field, count) = "System design needs #{count.min}-#{count.max} usable #{field}"

    def judge_guidance_with(mode_line)
      "Solve it before judging: sketch a design from the stated requirements and constraints alone. Reject as underdetermined " \
        "if designing it means guessing at a requirement the section never states. Reject as scope_mismatch if the reasoning " \
        "it asks for does not match the level, such as a junior task that asks about scale. #{mode_line} When you edit, you " \
        "may reword the title, scenario, question and teaching note; never change a requirement, a constraint or a step."
    end

    def reject_unusable_parts!(section, support_mode)
      if support_mode == ExerciseSection::SupportModes::GUIDED
        return if Parts.usable?(section, short_text: ->(value) { short_text?(value) }, key_text: ->(value) { key_text?(value) })

        refuse!("parts_unusable", "Guided system design has no usable parts and synthesis")
      elsif Parts.provided?(section)
        refuse!("parts_unexpected", "Independent system design must not break the design into parts")
      end
    end

    def list_context(label, items)
      "#{label}:\n#{items.map.with_index(1) { |item, number| "#{number}. #{item}" }.join("\n")}" if items.is_a?(Array) && items.any?
    end

    def context_lists(section)
      [ list_context("Requirements", section[REQUIREMENTS_FIELD]), list_context("Constraints", section[CONSTRAINTS_FIELD]) ].compact.join("\n")
    end

    def reference_lines(section)
      key = section[ANSWER_KEY_FIELD].is_a?(Hash) ? section[ANSWER_KEY_FIELD] : {}
      decisions = Array(key["key_decisions"]).join("; ")
      "Reference design (hidden from the engineer, known here for grading; one viable design, not the only answer): " \
        "#{key["reference_design"]}#{" Decisions it turns on: #{decisions}" if decisions.present?}"
    end

    def answer_lines(section, answer)
      steps = Parts.read(section, answer)
      return guided_answer_lines(steps) if steps.any?

      "Support: Independent (no breakdown of the design was given).\n#{UserText.labelled('Their answer:', answer)}"
    end

    def guided_answer_lines(steps)
      lines = steps.map { |step| [ "Step #{step.number}: #{step.prompt}", step_lines(step) ].join("\n") }
      "Support: Guided (the engineer answered these steps).\n#{lines.join("\n")}"
    end

    def step_lines(step)
      return UserText.labelled("Their answer:", step.given) unless step.choice?

      sample = step.key.is_a?(Hash) ? "The sample design chose #{step.key["best"].to_s.upcase}. Why: #{step.key["why"]}" : "(no key)"
      "#{step.choices_line}\nAnswer key (hidden from the engineer, known here for grading): #{sample}\n" \
        "Their choice: #{step.chosen_text ? "#{step.given.upcase}. #{step.chosen_text}" : '(none)'}"
    end
  end
end
