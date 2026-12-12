class FindingReviewEvidence
  EFFECT = "finding_effect"
  RECENT_COUNT = 3

  Evidence = Data.define(:outcome, :assistance, :source_response_id, :source_date, :response_id, :work_date,
    :section_key, :finding_text, :original_answer_quote, :artifact_quote, :answer_quote, :effect, :aids) do
    def initialize(aids: nil, **fields) = super(aids: aids, **fields)
    def resolved? = effect == "resolved"
    def normal_retry? = effect == "normal_retry"
  end

  def self.options(response, sections)
    options = {}
    options[:finding_source] = true if sections.any? { |key| FindingSource.eligible_section?(response, key) }
    target = response.daily_exercise.finding_target
    options[:finding_target] = target if target.is_a?(Hash) && sections.include?(target["section_key"])
    options
  end

  def self.scheduled_section?(response, section)
    exercise = response.daily_exercise
    target = exercise.finding_target
    return false unless target.is_a?(Hash) && target["section_key"] == section && response.user_id == exercise.user_id

    practice = delivered_practice(response, lock: false)
    return false unless practice&.scheduled_at && practice.source_response.date < exercise.date
    return false unless practice.bucket == ConceptBucket.for(section, exercise.language) && acceptance_by_delivery?(exercise, practice)

    FindingTargetGrade.criterion_for_artifact(source: practice.graded_source, target: target, data: response.section_data(section)).present?
  end

  def self.acceptance_by_delivery?(exercise, practice)
    receipt = exercise.finding_acceptance
    accepted = Time.iso8601(receipt.fetch("scheduled_at"))
    receipt == { "practice_id" => practice.id, "scheduled_at" => accepted.utc.iso8601(6) } &&
      accepted <= exercise.generated_at && accepted <= practice.scheduled_at
  rescue ArgumentError
    false
  end
  private_class_method :acceptance_by_delivery?

  # The review transaction holds the owner and response locks before locking the finding.
  def self.record!(response, sections)
    sections.each do |key|
      review = response.ai_review.fetch(key)
      review.delete(EFFECT) if review.is_a?(Hash)
    end
    target = response.daily_exercise.finding_target
    return unless target.is_a?(Hash) && sections.include?(target["section_key"])

    key = target["section_key"]
    practice = delivered_practice(response, lock: true)
    return unless practice&.status == "scheduled" && practice.acceptance_identity.eql?(response.daily_exercise.finding_acceptance)

    evidence = assessed(response, key, practice, target)
    return unless evidence

    response.ai_review.fetch(key)[EFFECT] = evidence.effect
    practice.update!(status: "resolved") if evidence.resolved?
  end

  def self.for(response, section, practices: nil, for_comparison: false)
    effect = recorded_effect(response, section)
    return unless effect

    practice = practices ? practices[delivered_practice_id(response)] : delivered_practice(response, lock: false)
    return unless practice

    source = for_comparison ? practice.current_source : practice.graded_source
    evidence = assessed(response, section, practice, response.daily_exercise.finding_target, source: source)
    evidence.with(aids: response.section_aids_record.section(section)) if evidence && evidence.effect == effect
  end

  def self.practices_for(user, responses)
    ids = responses.filter_map do |response|
      next unless response.user_id == user.id

      target = response.daily_exercise.finding_target
      delivered_practice_id(response) if target.is_a?(Hash) && recorded_effect(response, target["section_key"])
    end.uniq
    return {} if ids.empty?

    practice_scope(user).where(id: ids).index_by(&:id)
  end

  def self.recent_for(user)
    responses = user.daily_responses.submitted.joins(:daily_exercise).where("daily_exercises.plan_notes ? 'finding_target'")
      .where("jsonb_path_exists(ai_review, '$.*.finding_effect ? (@ == \"resolved\" || @ == \"normal_retry\")')")
      .preload(:daily_exercise).order(date: :desc, id: :desc).limit(RECENT_COUNT)
    practices = practices_for(user, responses)
    ActiveRecord::Associations::Preloader.new(records: practices.values.map(&:source_response), associations: :review_objections).call
    responses.filter_map do |response|
      target = response.daily_exercise.finding_target
      self.for(response, target["section_key"], practices: practices, for_comparison: true) if target.is_a?(Hash)
    end
  end

  def self.normal_retry_keys(user, practices)
    practices = practices.select { |practice| practice.status == "scheduled" && practice.scheduled_at }
    return [] if practices.empty?

    history = user.daily_responses.submitted.joins(:daily_exercise)
    matches = practices.map do |practice|
      history.where(daily_responses: { date: (practice.source_response.date.next_day).. })
        .where("daily_exercises.plan_notes @> ?", { finding_acceptance: practice.acceptance_identity }.to_json)
        .where("daily_responses.ai_review -> ? ->> ? = ?", practice.section_key, EFFECT, "normal_retry")
    end.reduce(&:or)
    ids = matches.distinct.pluck(Arel.sql("daily_exercises.plan_notes #>> '{finding_acceptance,practice_id}'"))
    practices.filter_map { |practice| practice.finding_key if ids.include?(practice.id.to_s) }
  end

  def self.recorded_effect(response, section)
    review = response.ai_review[section] if response.ai_review.is_a?(Hash)
    effect = review[EFFECT] if review.is_a?(Hash)
    effect if %w[resolved normal_retry pending].include?(effect)
  end

  def self.delivered_practice_id(response)
    acceptance = response.daily_exercise.finding_acceptance
    acceptance["practice_id"] if acceptance.is_a?(Hash) && acceptance["practice_id"].is_a?(Integer) && acceptance["scheduled_at"].is_a?(String)
  end

  def self.practice_scope(user)
    user.finding_practices.preload(source_response: :daily_exercise)
  end

  def self.delivered_practice(response, lock:)
    id = delivered_practice_id(response)
    return unless id

    practices = practice_scope(response.user)
    practices = practices.lock("FOR UPDATE OF finding_practices") if lock
    practices.find_by(id: id)
  end

  def self.assessed(response, section, practice, target, source: practice.graded_source)
    review = response.ai_review.fetch(section)
    return unless ReviewedSectionResults.current_rubric?(review) && review["ungradable"] != true
    return unless practice.source_response.date < response.date
    return unless source
    result = FindingTargetGrade.verified_result(response, section, target, source)
    return unless result

    assistance = adjustment(response.section_data(section))
    effect = if result["outcome"] != "addressed" || assistance == "unknown"
      "pending"
    elsif %w[simplified guided].include?(assistance)
      "normal_retry"
    else
      "resolved"
    end
    Evidence.new(outcome: result["outcome"], assistance: assistance, source_response_id: source.response_id, source_date: practice.source_response.date,
      response_id: response.id, work_date: response.date, section_key: section, finding_text: source.finding_text, effect: effect,
      original_answer_quote: source.answer_quote, artifact_quote: result["artifact_quote"], answer_quote: result["answer_quote"])
  end

  def self.adjustment(data)
    return "unknown" unless KindDifficulty::LEVELS.include?(data["pitched_at"])

    return "guided" if ExerciseSection::SupportModes.guided?(data)

    mode = data["practice_adjustment"]
    return "simplified" if mode == "simplified" && SectionDemand.reduced?(data)
    return mode if %w[normal normal_retry support].include?(mode) && SectionDemand.normal?(data)

    "unknown"
  end
  private_class_method :recorded_effect, :practice_scope, :delivered_practice_id, :delivered_practice, :assessed, :adjustment
end
