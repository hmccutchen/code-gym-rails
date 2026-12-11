# Language-independent kinds record under their own bucket; a nil language passes through as a nil bucket.
class ConceptBucket
  ARCHITECTURE       = "architecture".freeze
  PLAN_REVIEW        = "plan_review".freeze
  AMBIGUITY_HUNT     = "ambiguity_hunt".freeze
  PSEUDOCODE_TO_CODE = "pseudocode_to_code".freeze
  SYSTEM_DESIGN      = "system_design".freeze
  DEBUGGING          = "debugging".freeze

  SPECIAL_BUCKETS = {
    ARCHITECTURE       => ARCHITECTURE,
    PLAN_REVIEW        => PLAN_REVIEW,
    AMBIGUITY_HUNT     => AMBIGUITY_HUNT,
    PSEUDOCODE_TO_CODE => PSEUDOCODE_TO_CODE,
    SYSTEM_DESIGN      => SYSTEM_DESIGN,
    DEBUGGING          => DEBUGGING
  }.freeze

  # Only offered kinds' buckets: a kind registered before it is offered reaches no Learn list, guide, drill or recall.
  LANGUAGE_INDEPENDENT = SPECIAL_BUCKETS.select { |key, _bucket| ExerciseSection.find(key).offered? }.values.freeze

  # Reads the setting, never User#language_for_today, so a library does not change with tomorrow's roll.
  def self.language_buckets_for(language)
    language == "mixed" ? DailyExercise::LANGUAGES : [ language ]
  end

  def self.slice_for(language)
    language_buckets_for(language) + LANGUAGE_INDEPENDENT
  end

  def self.valid_identity?(concept:, bucket:)
    concept.is_a?(String) && bucket.is_a?(String) && (language_buckets_for("mixed") + SPECIAL_BUCKETS.values).include?(bucket) &&
      vocabulary_for(bucket).include?(concept)
  end

  def self.valid_kind_identity?(kind:, concept:, bucket:)
    ExerciseSection.keys.include?(kind) && valid_identity?(concept: concept, bucket: bucket) &&
      DailyExercise::LANGUAGES.any? { |language| self.for(kind, language) == bucket }
  end

  def self.families(bucket)
    recording = ExerciseSection.offered.select { |kind| DailyExercise::LANGUAGES.any? { |language| self.for(kind.key, language) == bucket } }
    ExerciseSection.families & recording.map(&:family)
  end

  def self.for(sections, language)
    Array(sections).each do |section|
      special = SPECIAL_BUCKETS[section.to_s]
      return special if special
    end
    language
  end

  # Raises on a miss rather than returning [], which a caller would read as "nothing is due".
  def self.vocabulary_for(bucket)
    ConceptVocabulary.for_language(bucket)
  end
end
