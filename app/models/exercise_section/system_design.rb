# Design notes: docs/code-notes/app/models/exercise_section/system_design.md
class ExerciseSection::SystemDesign < ExerciseSection
  extend ExerciseSection::SupportModes
  extend ExerciseSection::GuidedSteps::Kind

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

  INDEPENDENT_JUDGE_LINE = "The learner gets no breakdown of the design. Reject as reasoning_failure if anything they can see " \
    "names the parts to build, a data store, a queue, a pattern or an architecture.".freeze

  def self.family = ExerciseSection::Families::SYSTEM_DESIGN

  class << self
    def vocabulary_key = :system_design

    def guided_steps = Parts::CONFIG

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

    def reference_opens_before_answer?(_section) = false

    def generation_guidance(vocabulary:, support_mode: nil, **)
      Generation.guidance(vocabulary: vocabulary, support_mode: support_mode)
    end

    def schema_fragment(support_mode: nil, **) = Generation.schema_fragment(support_mode: support_mode)

    def refusal_codes = %w[requirements_unusable constraints_unusable parts_unusable parts_unexpected answer_key_incomplete]

    def reject_unusable!(section, support_mode: nil, **)
      requirements = list_refusal(section, REQUIREMENTS_FIELD, "functional requirement", REQUIREMENT_COUNT)
      refuse!("requirements_unusable", requirements) if requirements
      constraints = list_refusal(section, CONSTRAINTS_FIELD, "constraint", CONSTRAINT_COUNT)
      refuse!("constraints_unusable", constraints) if constraints
      reject_unusable_steps!(section, support_mode)
      reason = key_reason(section[ANSWER_KEY_FIELD])
      refuse!("answer_key_incomplete", "System design answer key has no usable reference_design: #{reason}") if reason
    end

    def arrange!(section, **)
      key = section[ANSWER_KEY_FIELD]
      decisions = PlantedKey.list(key["key_decisions"], max: KEY_DECISION_COUNT.max) { |decision| PlantedKey.text(decision) }
      arrange_guided_steps!(section, key: { "reference_design" => key["reference_design"].strip, "key_decisions" => decisions })
    end

    def prompt_context(section) = context_lists(section).presence

    def judge_task = "Design a small system that meets the stated requirements within the stated constraints."

    def reference_check_guidance
      <<~TEXT.chomp
        Trace how the reference design and its key decisions meet each functional requirement and each constraint.
        Reject if the design omits an essential capability, violates a limit or relies on incompatible decisions. Trace material failure conditions implied by the task and check whether the parts can work together as claimed.
      TEXT
    end

    def judge_guidance = judge_guidance_with(INDEPENDENT_JUDGE_LINE)

    def judge_guidance_for(section)
      ExerciseSection::SupportModes.guided?(section) ? judge_guidance_with(guided_judge_line) : judge_guidance
    end

    def review_context(section:, answer:, rating:)
      [
        "System design (#{section["title"]}): #{section["question"]}",
        "Scenario: #{section["scenario"]}",
        context_lists(section).presence,
        reference_lines(section),
        guided_answer_lines(section, answer),
        "Their self-rating: #{rating.presence || '(none given)'}"
      ].compact.join("\n")
    end

    def grading_note(section:, answer:)
      "Main point: a design that meets the stated requirements within the stated constraints, at the depth the level asks for.\n" \
        "Essential pieces: every stated requirement is met by some part of the design, every stated constraint is addressed, and " \
        "what each part owns and how the parts interact is clear. The reference design is one viable design, shown only as an " \
        "illustration: a different design that meets the requirements and constraints with sound reasoning is not a miss, and " \
        "differing from the reference is never a miss. Never mark down anything the task and level did not ask for. " \
        "#{guided_grading_sentence}"
    end

    private

    def list_refusal(section, field, noun, count)
      reason = list_reason(section[field], field, noun, count)
      "System design has no usable #{field}: #{reason}" if reason
    end

    def list_reason(items, field, noun, count)
      return "#{field} is not a list" unless items.is_a?(Array)
      unless count.cover?(items.size)
        return "has #{ExerciseSection::GuidedSteps.counted(items, noun)}, needs #{ExerciseSection::GuidedSteps.range(count)}"
      end

      items.each_with_index.lazy.filter_map do |item, index|
        ExerciseSection::GuidedSteps.text_reason("#{noun} #{index + 1}", item, MAX_SHORT_TEXT_LENGTH)
      end.first
    end

    def key_reason(key)
      return "#{ANSWER_KEY_FIELD} is not an object" unless key.is_a?(Hash)

      ExerciseSection::GuidedSteps.text_reason("reference_design", key["reference_design"], PlantedKey::MAX_LENGTH)
    end

    def judge_guidance_with(mode_line)
      "Solve it before judging: sketch a design from the stated requirements and constraints alone. Reject as underdetermined " \
        "if designing it means guessing at a requirement the section never states. Reject as scope_mismatch if the reasoning " \
        "it asks for does not match the level, such as a junior task that asks about scale. #{mode_line} When you edit, you " \
        "may reword the title, scenario, question and teaching note; never change a requirement, a constraint or a step."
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
  end
end
