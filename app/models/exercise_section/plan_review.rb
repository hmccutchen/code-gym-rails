# Scaffolded because the answer has two predictable parts: what's wrong, and what to push back on.
class ExerciseSection::PlanReview < ExerciseSection
  extend PlantedKey::Kind

  HIDDEN_KEY_LINE = PlantedKey.hidden_key_line(fields: %w[title question scenario answer_scaffold teaching_note], before: "reads the plan", quoted: "the plan text").freeze

  DEFAULT_SCAFFOLD = [
    "What's wrong:",
    "What you'd push back on before approving:"
  ].freeze

  FLAW_CATEGORIES = %w[technical_anti_pattern scope_creep unflagged_behavior_change].freeze

  RUNG_GUIDANCE = {
    "junior" => "The planted flaws are plainly visible against the request; explain each flaw and the pushback it needs.",
    "mid_level" => "To find the planted flaws, connect each proposed step to the request and explain the needed pushback.",
    "senior" => "Expose the planted flaws through an interacting constraint in the stated plan; explain each consequence and pushback.",
    "principal_engineer" => "Weigh the planted flaws' system-wide consequences and correction costs; keep the same flaw categories and count."
  }.freeze

  # Only the runaway case needs bounding: the generator is asked for 2-3.
  MAX_PLANTED_FLAWS = 4

  def self.family = ExerciseSection::Families::ENGINEERING_JUDGMENT

  def self.default_scaffold
    DEFAULT_SCAFFOLD
  end

  def self.practice_guidance(mode:)
    "#{super} Preserve the planted flaw count and categories. Keep the concept, flaws, and pushback hidden."
  end

  def self.finding_host?(_plan, files:) = true

  def self.finding_artifact?(section) = section["plan_excerpt"].is_a?(String)

  def self.demand_mode(_plan) = :plan_review

  def self.demand_quote_fields = %w[plan_excerpt scenario question]

  def self.demand_supported?(section, mode:)
    mode.to_s == key && section.is_a?(Hash) && section["plan_excerpt"].is_a?(String) && section["plan_excerpt"].present?
  end

  def self.key_context_fields = %w[plan_excerpt]

  def self.glossary_shown_before_submission? = false

  def self.concept_shown_before_submission?(_section) = false

  def self.quoted_key_texts(key) = Array(key&.dig("flaws")).map { |flaw| flaw["flaw"] }

  def self.normalize_planted_key(section)
    raw   = section[PlantedKey::FIELD]
    flaws = PlantedKey.list(raw.is_a?(Hash) ? raw["flaws"] : nil, max: MAX_PLANTED_FLAWS) { |flaw| normalize_flaw(flaw) }
    { "flaws" => flaws } if flaws.any?
  end

  def self.normalize_flaw(flaw)
    cleaned = PlantedKey.fields(flaw, %w[flaw pushback])
    category = flaw["category"] if cleaned && FLAW_CATEGORIES.include?(flaw["category"])
    category ? { "category" => category }.merge(cleaned) : cleaned
  end
  private_class_method :normalize_flaw

  def self.vocabulary_key
    :plan_review
  end

  def self.judge_task
    "Find the planted flaws across levels and say what to push back on before approving."
  end

  def self.reference_check_guidance
    <<~TEXT.chomp
      Trace each flaw to the plan excerpt and the stated request. Check that the quoted step exists, that the claimed consequence follows and that the pushback addresses it.
      Reject invented defects, unsupported scope or behavior claims, and fixes that leave the problem in place or break a stated constraint.
    TEXT
  end

  def self.discovery?
    true
  end

  # The improvement is a rewritten prose plan, so calling it "Improved code" would misdescribe it.
  def self.improved_code_label
    "Revised plan"
  end

  def self.improved_code_prose?
    true
  end

  def self.generation_guidance(vocabulary:, label:, **)
    <<~GUIDANCE.chomp
      - The "#{key}" section is a PLAN REVIEW: "plan_excerpt" is a short prose implementation plan, framed as if written by an AI assistant, short enough to review in one sitting (2-4 short paragraphs or a short numbered list, never a full design doc). It must contain 2-3 planted flaws that span levels — one real technical anti-pattern, one scope-creep item, one unflagged behavior change — never three of the same category.
      - Choose the plan_review concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
      #{HIDDEN_KEY_LINE}
    GUIDANCE
  end

  def self.schema_fragment(label:, **)
    <<~SCHEMA.chomp
      "plan_review": {
          "title":    "string — short name for the plan/decision under review",
          "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",
          "plan_excerpt": "string — a short prose implementation plan, framed as if written by an AI assistant, containing 2-3 planted flaws spanning levels: one real technical anti-pattern, one scope-creep item, one unflagged behavior change",
          "question": "string — what to evaluate before approving this plan",
          "answer_scaffold": ["string — a labelled part of a complete answer to THIS review", "string — another part"],
          "teaching_note": "string — 1-2 sentence hint toward HOW to reason, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary",
          "answer_key": {
            "flaws": [{ "category": "string — #{FLAW_CATEGORIES.join(' | ')}", "flaw": "string — a few sentences: what is wrong, quoting the plan in backticks", "pushback": "string — a few sentences: what a reviewer should ask for" }, "... (one entry per planted flaw)"]
          }
        }
    SCHEMA
  end

  def self.review_context(section:, answer:, rating:)
    <<~CONTEXT.chomp
      Plan Review (#{section["title"]}): #{section["question"]}
      Plan excerpt: #{section["plan_excerpt"]}
      #{answer_lines(answer, rating)}
    CONTEXT
  end

  def self.grading_note(section:, answer:)
    "Main point: at least one of the planted flaws, recognized and explained.\n" \
    "Essential pieces: each planted flaw (a technical anti-pattern, a scope-creep item, an unflagged behavior change), with pushback that says why. Judge whether the reasoning is sound, not whether it matches one exact wording."
  end

  def self.improved_code_instruction(section:, answered:)
    answered ? "a revised version of the plan that addresses what they missed" : "a revised version of the plan that fixes the flaws a reviewer should push back on"
  end
end
