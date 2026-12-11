# Unscaffolded on purpose: labels would hint at the planted ambiguities. Ignores the day's scenario flavor.
class ExerciseSection::AmbiguityHunt < ExerciseSection
  # The generator's target, not a bound: nothing downstream reads it.
  PLANTED_COUNT = 4

  # Only the runaway case needs bounding: a list of 3 or 5 still grades.
  MAX_PLANTED = PLANTED_COUNT * 2

  PLANTED_FIELD = "planted_ambiguities".freeze

  RUNG_GUIDANCE = {
    "junior" => "The task is to clarify the full planted set of concrete missing behaviors in the request.",
    "mid_level" => "To find the planted gaps, trace the request through realistic use and ask what remains undefined.",
    "senior" => "Find the planted gaps where interacting requirements leave behavior undefined; ask questions rather than inventing answers.",
    "principal_engineer" => "Find the planted gaps whose answers have system-wide consequences; clarify the choices without inventing requirements."
  }.freeze

  def self.family = ExerciseSection::Families::SYSTEM_DESIGN

  def self.vocabulary_key
    :ambiguity_hunt
  end

  def self.practice_guidance(mode:)
    "#{super} Keep exactly #{PLANTED_COUNT} planted ambiguities. Never name the hidden concept or hint at a planted ambiguity."
  end

  def self.answer_key_fields
    [ PLANTED_FIELD ]
  end

  def self.refusal_codes = %w[planted_ambiguities_missing]

  def self.glossary_shown_before_submission? = false

  def self.concept_shown_before_submission?(_section) = false

  # Refuses an empty list, the only grading ground truth; a wrong count is fine and a long list is truncated.
  def self.reject_unusable!(section, **)
    planted = PlantedKey.list(section[PLANTED_FIELD], max: MAX_PLANTED) { |entry| PlantedKey.text(entry) }
    refuse!("planted_ambiguities_missing", "Ambiguity hunt returned no usable #{PLANTED_FIELD} to grade coverage against") if planted.empty?

    section[PLANTED_FIELD] = planted
  end

  def self.improved_code?
    false
  end

  def self.judge_task
    "List what needs clarifying before a spec could be written."
  end

  def self.generation_guidance(vocabulary:, label:, **)
    <<~GUIDANCE.chomp
      - The "#{key}" section is an AMBIGUITY HUNT: "request" is a vague feature ask, 2-4 sentences, phrased the way a stakeholder or PM would ask for it — not an engineer. It must contain EXACTLY #{PLANTED_COUNT} deliberately planted ambiguities, listed in "planted_ambiguities". Each must be a genuine gap — a missing scope boundary, an undefined edge case, no stated success criteria, an unstated data implication, or an undefined permissions model — never something "request" already answers.
      - "planted_ambiguities" is HIDDEN test data used only for grading. Never restate, hint at, or echo any of it inside "request", "question", or "teaching_note" — doing so would give away the answer before the engineer reads the request.
      - Choose the ambiguity_hunt concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
    GUIDANCE
  end

  def self.schema_fragment(label:, **)
    <<~SCHEMA.chomp
      "ambiguity_hunt": {
          "title":    "string",
          "scenario": "string — the concrete business-domain framing, drawn from Code Gym-style feature requests (a daily-practice app's own features) and NOT from the scenario flavors listed above — the engineer reasons about ambiguity in a domain they already know",
          "request":  "string — a vague feature request, 2-4 sentences, phrased the way a stakeholder or PM would ask for it, not an engineer",
          "planted_ambiguities": ["string — one specific ambiguity deliberately left in \\"request\\"", "... (exactly #{PLANTED_COUNT} total)"],
          "question": "string — e.g. 'What would you need clarified before writing a spec for this?'",
          "teaching_note": "string — 1-2 sentence hint toward HOW to reason, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary"
        }
    SCHEMA
  end

  def self.review_context(section:, answer:, rating:)
    <<~CONTEXT.chomp
      Ambiguity Hunt (#{section["title"]}): #{section["question"]}
      Request: #{section["request"]}
      Planted ambiguities (hidden from the engineer, known here for grading): #{Array(section[PLANTED_FIELD]).join('; ')}
      #{answer_lines(answer, rating)}
    CONTEXT
  end

  def self.grading_note(section:, answer:)
    "Grade coverage against the PLANTED ambiguities listed in the context above (the \"Planted ambiguities\" line) — do not invent your own list.\n" \
    "Main point: at least one planted ambiguity identified.\n" \
    "Essential pieces: the planted ambiguities that would most likely get the feature built wrong if nobody asked. In \"missed\", name every planted ambiguity the engineer did not identify, but list only those as essential gaps, so the rating does not depend on how many were planted. In \"correct\", credit each one they did identify, AND credit (without penalty) any additional legitimate ambiguity they found that wasn't planted; an extra one like that is the kind of addition the rubric credits beyond solid."
  end

  def self.miss_reason
    "what a team would likely build wrong if nobody asked, described in this request's terms. " \
      "Give this reason only for a planted ambiguity they missed"
  end
end
