class ImmediateFindingPlan
  class Ineligible < StandardError; end

  JUDGE_RETRIES = 1
  PUBLIC_FIELDS = (%w[title scenario question starter_code] + FindingCriterion::ALL.map(&:artifact_field) +
    ExerciseSection.all.flat_map(&:finding_fields)).uniq.freeze
  attr_reader :finding, :kind, :daily_kinds, :difficulty, :rung

  def self.generation_budget
    judgment = CallProfiles.worst_case_seconds_for("judge_section")
    first_pass = CallProfiles.worst_case_seconds_for("generate_exercise") + judgment
    first_pass + JUDGE_RETRIES * (CallProfiles.worst_case_seconds_for("retry_section") + judgment)
  end

  def self.eligible?(user:, source:, language:, paused_concepts: nil)
    return false unless source.is_a?(FindingSource) && source.user_id == user.id && DailyExercise::LANGUAGES.include?(language)
    return false unless ConceptBucket.language_buckets_for(user.language).include?(language)

    kind = ExerciseSection.find(source.section_key)
    criterion = FindingCriterion.find(source.criterion, version: source.criterion_version)
    return false unless criterion && criterion.kind == source.section_key && criterion.concept == source.concept
    return false unless ExerciseSection.pickable(daily: DailyKinds.for(user)).include?(kind) && kind.immediate_finding?

    rung = KindDifficulty.for(user).rung_for(kind, skill_level: user.skill_level)
    hosts = DayHosts.new(language, mode: :application_code, rungs: { kind => rung })
    return false unless hosts.can_tag?(kind, source.concept, source.bucket)
    return !paused_concepts.include?([ source.bucket, source.concept ]) if paused_concepts

    !user.concept_masteries.tier_paused.exists?(language: source.bucket, concept: source.concept)
  end

  def self.for(user, source, language:)
    raise Ineligible unless eligible?(user: user, source: source, language: language)
    finding = FindingJudgment.current(user, source, language: language)
    raise Ineligible unless finding

    new(user, finding)
  end

  def self.public_fields(section) = section.slice(*PUBLIC_FIELDS)

  def initialize(user, finding)
    @finding = finding
    @kind = ExerciseSection.for(finding.criterion.kind)
    @daily_kinds = DailyKinds.for(user)
    @difficulty = KindDifficulty.for(user)
    @rung = difficulty.rung_for(kind, skill_level: user.skill_level)
  end

  def fields = (%w[title scenario question] + [ finding.criterion.artifact_field ] + kind.finding_fields + (kind.code_fields & PUBLIC_FIELDS)).uniq

  def shape = (fields + [ "concept" ]).index_with("string").merge(kind.finding_shape)
  def code_review_mode = :application_code
  def judge_retries(_kind) = JUDGE_RETRIES
  def notes(**) = {}

  def section_for(ingested)
    section = ingested.fetch(kind.key)
    visible = section.slice(*fields)
    texts = visible.map { |field, value| declared_texts(field, value) }
    valid = texts.none?(nil) && visible["question"].present? && visible[finding.criterion.artifact_field].present? &&
      texts.flatten.sum(&:length) <= FindingCriterion::MAX_ARTIFACT
    raise ProviderError::InvalidResponseError, "Invalid short application" unless valid && kind.finding_artifact?(section)

    visible.merge(section.slice("concept", "pitched_at"))
  end

  private

  def declared_texts(field, value)
    texts = shape.fetch(field).is_a?(Array) ? value : [ value ]
    texts if texts.is_a?(Array) && texts.all?(String)
  end
end
