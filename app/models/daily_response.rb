# Design notes: docs/code-notes/app/models/daily_response.md
class DailyResponse < ApplicationRecord
  belongs_to :user, inverse_of: :daily_responses
  belongs_to :daily_exercise
  has_many :finding_practices, foreign_key: :source_response_id, inverse_of: :source_response, dependent: :delete_all
  has_many :latest_section_rating_revisions, -> { latest_per_section }, class_name: "SectionRatingRevision", inverse_of: :daily_response
  has_many :review_objections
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

  include ReviewQueries
  include PseudocodeRounds
  include DebuggingStages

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

  def history_page
    user.daily_responses.submitted.where(date: date.next_day..).count.div(HISTORY_PAGE_SIZE) + 1
  end

  def submitted? = submitted_at.present?
  def practice_started? = submitted? || answers.values.any?(&:present?) || section_ratings.present? || debugging_stage_frozen?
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

  def self_rating_for(section)
    rating = section_ratings[section.to_s] if section_ratings.is_a?(Hash)
    rating if SELF_RATINGS.include?(rating)
  end
  def self_rating_favorable?(section)  = SELF_RATING_FAVORABLE.include?(self_rating_for(section))

  def rating_revisable?(section)
    self_rating_for(section).present? && graded_section?(section)
  end

  def graded_section?(section)
    return false unless assessed_sections.include?(section)
    daily_exercise.user_id == user_id && section_data(section).is_a?(Hash) && ai_review.fetch(section)["ungradable"] != true
  end

  def latest_rating_revision_for(section)
    if association(:latest_section_rating_revisions).loaded?
      latest_section_rating_revisions.detect { |row| row.section_key == section }
    else
      latest_section_rating_revisions.find_by(section_key: section)
    end
  end

  def planned_self_rating_for(section)
    original = self_rating_for(section)
    latest_rating_revision_for(section)&.rating || original if original
  end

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
      section_data = exercise&.problem_set&.dig(section.to_s)
      kind         = ExerciseSection.find(section) || ExerciseSection
      cleaned      = kind.clean_answer(value, section_data: section_data)
      decoded      = kind.decode_answer(cleaned, exercise: exercise, key: section.to_s, section_data: section_data)
      next if decoded.nil?

      normalized[section] = substantive_answer(section, decoded, section_data).empty? ? "" : decoded
    end
  end

  def section_data(section)
    daily_exercise&.problem_set&.dig(section.to_s)
  end

  def answered?(section)
    self.class.answered?(section, answers[section.to_s], section_with_stages(section))
  end

  def answer_for(section)
    (ExerciseSection.find(section) || ExerciseSection).answer_for(answers[section.to_s], section_with_stages(section))
  end

  def answer_in_words(section)
    (ExerciseSection.find(section) || ExerciseSection).answer_in_words(answers[section.to_s], section_with_stages(section))
  end

  def self.draft_rating_value?(value) = value.nil? || SELF_RATINGS.include?(value)

  def assign_draft_ratings(incoming)
    accepted = (incoming || {}).slice(*section_keys).select { |_, value| self.class.draft_rating_value?(value) }
    self.section_ratings = section_ratings.merge(accepted).compact if submitted_at_in_database.nil?
  end

  def section_aids_record = SectionAids.read(section_aids)

  def merge_draft_aids(incoming)
    self.section_aids = section_aids_record.merge_draft(incoming, sections: section_keys).to_h if submitted_at_in_database.nil?
  end

  def record_aids_on_submit(duck_use)
    self.section_aids = section_aids_record.record(duck_use: duck_use.slice(*section_keys)).to_h if submitted_at_in_database.nil?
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
    frozen = section_keys.index_with { |key| frozen_debugging_stage_count(key) }.select { |_, count| count.positive? }
    saved_draft = Digest::SHA256.hexdigest([ answers.sort, section_ratings.sort, *([ frozen.sort ] if frozen.any?) ].to_json).first(16)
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
end
