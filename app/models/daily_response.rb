# Design notes: docs/code-notes/app/models/daily_response.md
class DailyResponse < ApplicationRecord
  belongs_to :user, inverse_of: :daily_responses
  belongs_to :daily_exercise
  has_many :review_follow_ups, dependent: :destroy

  SELF_RATINGS = %w[too_easy right_level too_hard].freeze
  SELF_RATING_FAVORABLE = SELF_RATINGS[0, 2].freeze
  SELF_RATING_UNFAVORABLE = (SELF_RATINGS - SELF_RATING_FAVORABLE).freeze

  AI_RATING_FAVORABLE   = %w[solid strong].freeze
  AI_RATING_UNFAVORABLE = %w[beginner developing].freeze
  AI_RATING_FIELD       = "rating".freeze

  DIFFICULTY_LEVELS = %w[straightforward moderate demanding].freeze

  MAX_DIFFICULTY_REASON_LENGTH = 200

  MAX_ALTERNATES_PER_SECTION = 2

  MAX_FOLLOW_UPS_PER_SECTION = 3

  HISTORY_PAGE_SIZE = 10

  validates :date, uniqueness: { scope: :user_id }

  scope :submitted, -> { where.not(submitted_at: nil) }
  scope :reviewed, -> { where.not(ai_review: [ nil, {} ]) }

  AI_REVIEW_FIELDS = {
    "correct"          => { list: true  },
    "missed"           => { list: true  },
    "better_questions" => { list: true  },
    "next_step"        => { list: false }
  }.freeze

  def self.ai_review_label(field, locale: I18n.locale)
    I18n.t("review.fields.#{field}", locale: locale)
  end

  def self.answered_kinds_for(user)
    submitted.where(user: user).where("jsonb_typeof(section_ratings) = 'object'")
             .distinct.pluck(Arel.sql("jsonb_object_keys(section_ratings)")).to_set
  end

  def self.with_ai_ratings_only(column, *columns)
    names = [ column, *columns ].map(&:to_s)
    unknown = names - column_names
    raise ArgumentError, "Unknown DailyResponse columns: #{unknown.join(", ")}" if unknown.any?

    select(*(names - [ "ai_review" ]).map { |name| arel_table[name] }, ai_ratings_projection).readonly
  end

  def self.ai_ratings_projection
    review = "#{quoted_table_name}.#{connection.quote_column_name("ai_review")}"
    Arel.sql(sanitize_sql_array([ <<~SQL.squish, { field: AI_RATING_FIELD } ]))
      CASE WHEN jsonb_typeof(#{review}) = 'object' THEN
        COALESCE((SELECT jsonb_object_agg(section.key, CASE
                    WHEN jsonb_typeof(section.value) <> 'object' THEN section.value
                    WHEN section.value ? :field THEN jsonb_build_object(:field, section.value -> :field)
                    ELSE '{}'::jsonb END)
                  FROM jsonb_each(#{review}) AS section), '{}'::jsonb)
      ELSE #{review} END AS #{connection.quote_column_name("ai_review")}
    SQL
  end
  private_class_method :ai_ratings_projection

  def self.section_reviewed_condition(section)
    review = Arel::Nodes::InfixOperation.new("->", arel_table[:ai_review], section)
    Arel::Nodes::NamedFunction.new("jsonb_typeof", [ review ]).eq("object")
  end

  # A coarse prefilter: #assessed_sections still decides which graded kinds count.
  scope :rated_in, ->(kinds) { where(<<~SQL.squish, kinds: kinds, field: AI_RATING_FIELD, ratings: ConceptMastery::AI_RATING_RANK.keys) }
    EXISTS (SELECT 1 FROM unnest(ARRAY[:kinds]::text[]) AS kind WHERE daily_responses.ai_review -> kind ->> :field IN (:ratings))
  SQL

  def self.review_points(value)
    case value
    when Array then value.map { |v| v.to_s.strip }.reject(&:blank?)
    else            [ value.to_s.strip ].reject(&:blank?)
    end
  end

  # Entries are not stripped: that would delete the code block's first-line indentation.
  def self.improved_code_text(value)
    case value
    when Array then value.map(&:to_s).join("\n")
    else            value.to_s
    end.then { |text| text.blank? ? nil : text }
  end

  REVIEW_CLAIM_STALE_AFTER = 12.minutes

  include Claimable
  claim :reviewing, column: :reviewing_since, stale_after: REVIEW_CLAIM_STALE_AFTER

  def submitted? = submitted_at.present?
  def reviewed?  = ai_review.present?

  def review_provider_key = review_provider.presence || user.provider

  def replace_blocker
    return :reviewed if reviewed?

    :reviewing if reviewing?
  end

  def fully_reviewed?
    section_keys.all? { |key| section_reviewed?(key) }
  end

  def section_reviewed?(section)
    ai_review&.dig(section.to_s).is_a?(Hash)
  end

  def alternates_left(section)
    MAX_ALTERNATES_PER_SECTION - Array(review_alternates[section.to_s]).size
  end

  def follow_up_turns(section)
    review_follow_ups.select { |turn| turn.section == section.to_s }.sort_by { |turn| [ turn.created_at, turn.id ] }
  end

  def follow_ups_left(section)
    MAX_FOLLOW_UPS_PER_SECTION - follow_up_turns(section).count(&:role_user?)
  end

  def append_alternate!(section, alternate)
    with_lock do
      left = alternates_left(section)
      next :capped unless left.positive?

      stored = Array(review_alternates[section.to_s])
      update!(review_alternates: review_alternates.merge(section.to_s => stored + [ alternate ]))
      left - 1
    end
  end

  def append_follow_up!(section, question:, answer:)
    with_lock do
      left = follow_ups_left(section)
      next :capped unless left.positive?

      review_follow_ups.create!(section: section.to_s, role: :user, content: question)
      review_follow_ups.create!(section: section.to_s, role: :assistant, content: answer)
      left - 1
    end
  end

  def pseudocode_round(section)
    pseudocode_rounds[section.to_s] || {}
  end

  # Keyed on the timestamp: a critique that found no gaps stores [], which is not present?.
  def critiqued?(section)
    pseudocode_round(section)["critiqued_at"].present?
  end

  def translated?(section)
    pseudocode_round(section)["translated_at"].present?
  end

  def merge_pseudocode_round!(section, attrs)
    rounds = pseudocode_rounds.deep_dup
    rounds[section.to_s] = (rounds[section.to_s] || {}).merge(attrs).compact
    update!(pseudocode_rounds: rounds)
  end

  # Under the row lock: a critique round can be in flight, and this read-modify-write would overwrite it.
  def record_translation!(section, code:, pseudocode:)
    with_lock do
      merge_pseudocode_round!(section,
        "generated_code"  => code,
        "translated_from" => pseudocode,
        "translated_at"   => Time.current.iso8601)
    end
  end

  def pseudocode_critique_claimed?(section)
    claimed_at = pseudocode_round(section)["critique_claimed_at"]
    return false if claimed_at.blank?

    Time.zone.parse(claimed_at) > REVIEW_CLAIM_STALE_AFTER.ago
  end

  def claim_pseudocode_critique!(section, shown_scope:)
    token = Time.current.iso8601(6)
    daily_exercise.with_response_locked do |locked|
      next [ nil, :stale ] unless locked&.id == id && daily_exercise.draft_scope == shown_scope.to_s
      next [ nil, :already_checked ] if locked.critiqued?(section)
      next [ nil, :check_running ] if locked.pseudocode_critique_claimed?(section)

      locked.merge_pseudocode_round!(section, "critique_claimed_at" => token)
      [ token, nil ]
    end
  end

  def record_pseudocode_critique!(section, token, pseudocode:, gaps_found:, gaps:)
    with_lock do
      next false unless holds_pseudocode_critique?(section, token)

      merge_pseudocode_round!(section, "initial_pseudocode" => pseudocode, "gaps_found" => gaps_found, "critique" => gaps,
                                       "critiqued_at" => Time.current.iso8601, "critique_claimed_at" => nil)
      true
    end
  end

  def release_pseudocode_critique!(section, token)
    with_lock do
      merge_pseudocode_round!(section, "critique_claimed_at" => nil) if holds_pseudocode_critique?(section, token)
    end
  end

  def self_rating_for(section)
    rating = section_ratings[section.to_s] if section_ratings.is_a?(Hash)
    rating if SELF_RATINGS.include?(rating)
  end
  def self_rating_favorable?(section)  = SELF_RATING_FAVORABLE.include?(self_rating_for(section))

  def self.usable_difficulty(assessment)
    return unless assessment.is_a?(Hash) && DIFFICULTY_LEVELS.include?(assessment["level"])

    reason = assessment["reason"]
    { "level"  => assessment["level"],
      "reason" => (reason.is_a?(String) ? reason.strip : "").truncate(MAX_DIFFICULTY_REASON_LENGTH) }
  end

  def difficulty_for(section)
    self.class.usable_difficulty(ai_review&.dig(section.to_s, "difficulty"))
  end

  def ai_rating_for(section)
    return unless ai_review.is_a?(Hash) && ai_review[section.to_s].is_a?(Hash)
    return unless answered?(section)

    ai_review&.dig(section.to_s, AI_RATING_FIELD)
  end

  def ungradable_review?(section)
    review = ai_review[section.to_s] if ai_review.is_a?(Hash)
    review.is_a?(Hash) && review["ungradable"] == true &&
      ExerciseSection.find(section)&.grading_variant(section_data(section)).present?
  end

  def ai_rating_favorable?(section)   = AI_RATING_FAVORABLE.include?(ai_rating_for(section))
  def ai_rating_unfavorable?(section) = AI_RATING_UNFAVORABLE.include?(ai_rating_for(section))

  def self.substantive_answer(section, value, section_data = nil)
    kind = ExerciseSection.find(section)
    kind ? kind.substantive_answer(value, section_data) : value.to_s.strip
  end

  def self.answered?(section, value, section_data = nil)
    (ExerciseSection.find(section) || ExerciseSection).answered?(value, section_data)
  end

  def self.normalize_answers(answers, exercise)
    answers.to_h.each_with_object({}) do |(section, value), normalized|
      cleaned = UserText.clean(value, limit: UserText::MAX_ANSWER_LENGTH)
      section_data = exercise&.problem_set&.dig(section.to_s)
      kind         = ExerciseSection.find(section) || ExerciseSection
      decoded      = kind.decode_answer(cleaned, exercise: exercise, key: section.to_s, section_data: section_data)
      next if decoded.nil?

      normalized[section] = substantive_answer(section, decoded, section_data).empty? ? "" : decoded
    end
  end

  def section_data(section)
    daily_exercise&.problem_set&.dig(section.to_s)
  end

  def answered?(section)
    self.class.answered?(section, answers[section.to_s], section_data(section))
  end

  def answer_for(section)
    (ExerciseSection.find(section) || ExerciseSection).answer_for(answers[section.to_s], section_data(section))
  end

  def self.draft_rating_value?(value) = value.nil? || SELF_RATINGS.include?(value)

  def assign_draft_ratings(incoming)
    accepted = (incoming || {}).slice(*section_keys).select { |_, value| self.class.draft_rating_value?(value) }
    self.section_ratings = section_ratings.merge(accepted).compact if submitted_at_in_database.nil?
  end

  def matches_visible_draft?(visible_answers, visible_ratings)
    return false unless visible_answers.is_a?(Hash) && visible_ratings.is_a?(Hash)
    return false unless visible_answers.keys.sort == section_keys.sort && visible_answers.values.all? { |value| value.is_a?(String) }
    return false unless (visible_ratings.keys - section_keys).empty? && visible_ratings.values.all? { |value| self.class.draft_rating_value?(value) }

    normalized = self.class.normalize_answers(visible_answers, daily_exercise)
    return false unless normalized.keys.sort == section_keys.sort

    normalized == section_keys.index_with { |key| answers[key].to_s } &&
      visible_ratings.compact == section_ratings.slice(*section_keys)
  end

  def draft_token
    saved_draft = Digest::SHA256.hexdigest([ answers.sort, section_ratings.sort ].to_json).first(16)
    [ daily_exercise.draft_scope, id || "new", saved_draft ].join(":")
  end

  def section_keys
    daily_exercise&.active_section_keys || []
  end

  def answered_sections
    section_keys.select { |section| answered?(section) }
  end

  def assessed_sections
    return [] unless submitted? && readable_assessment?

    section_keys.select { |section| ConceptMastery::AI_RATING_RANK.key?(ai_rating_for(section)) }
  end

  def adaptation_section_keys = daily_exercise&.adaptation_section_keys || []

  def assessed_adaptation_sections = assessed_sections & adaptation_section_keys

  MASTERY_APPLICATION_FIELDS = %w[version legacy_sections processed_sections session_counted skip_attempts].freeze

  def self.decode_mastery_application(value)
    return {} if value == {}

    fields = value.is_a?(Hash) && value["version"] == 2 ? MASTERY_APPLICATION_FIELDS + %w[policy] : MASTERY_APPLICATION_FIELDS
    valid = value.is_a?(Hash) && value.keys.sort == fields.sort && value["version"].is_a?(Integer) && [ 1, 2 ].include?(value["version"])
    valid &&= value["policy"].eql?(2) if value.is_a?(Hash) && value["version"] == 2
    valid &&= [ true, false ].include?(value["session_counted"])
    valid &&= %w[legacy_sections processed_sections].all? do |field|
      keys = value[field]
      keys.is_a?(Array) && keys.uniq == keys && keys.all? { |key| ExerciseSection.keys.include?(key) }
    end
    valid &&= value["skip_attempts"].is_a?(Array) && value["skip_attempts"].uniq == value["skip_attempts"]
    valid &&= value["skip_attempts"].all? { |pair| pair.is_a?(Array) && pair.size == 2 && pair.all? { |item| item.is_a?(String) } }
    raise ArgumentError, "Invalid mastery application format" unless valid

    value.deep_dup
  end

  def mastery_receipt(previous_review_keys:, policy: 1)
    receipt = self.class.decode_mastery_application(mastery_application)
    return receipt unless receipt == {}

    fresh = { "version" => 1, "legacy_sections" => previous_review_keys.dup, "processed_sections" => [],
      "session_counted" => (previous_review_keys & assessed_adaptation_sections).any?, "skip_attempts" => [] }
    policy == 2 ? fresh.merge("version" => 2, "policy" => 2) : fresh
  end

  def completion_evidence?(sections: nil)
    assessed = assessed_sections
    return false if assessed.empty?

    selected = sections.nil? ? section_keys : section_keys & sections
    return false if selected.any? { |section| ungradable_review?(section) }

    (assessed & selected).any? && ((answered_sections & selected) - assessed).empty?
  end

  def answered_concept_tags
    concept_tags.slice(*answered_sections)
  end

  def mastery_evidence?(section) = ExerciseSection.for(section).mastery_evidence?(daily_exercise&.problem_set&.dig(section.to_s))

  def mastery_tag(section)
    return unless concept_tags.is_a?(Hash) && mastery_evidence?(section)

    concept = concept_tags[section]
    bucket = ConceptBucket.for(section, daily_exercise.language)
    [ bucket, concept ] if concept != "other" && ConceptBucket.vocabulary_for(bucket).include?(concept)
  end

  def submit_blocker
    answered = answered_sections
    if answered.empty?
      :unanswered
    elsif (answered - section_ratings.keys).any?
      :unrated
    end
  end

  def submittable?
    submit_blocker.nil?
  end

  def completeness
    total = section_keys.size
    return 0 if total.zero?

    (answered_sections.size / total.to_f * 100).round
  end

  def improved_code_visible?(section)
    kind = ExerciseSection.find(section)
    return false if kind && !kind.improved_code?

    count = user.concept_exposures.count_for(section, concept_tags[section.to_s], daily_exercise.language, on_or_before: date)
    count.nil? || count >= 2
  end

  private

  def readable_assessment?
    answers.is_a?(Hash) && ai_review.is_a?(Hash) &&
      daily_exercise&.problem_set.is_a?(Hash) && daily_exercise&.plan_notes.is_a?(Hash)
  end

  def holds_pseudocode_critique?(section, token) = token.present? && pseudocode_round(section)["critique_claimed_at"] == token
end
