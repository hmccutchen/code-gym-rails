class FindingReviewEvidence
  EFFECT = "finding_effect"
  RECENT_COUNT = 3

  Evidence = Data.define(:outcome, :assistance, :source_response_id, :source_date, :response_id, :work_date,
    :section_key, :finding_text, :artifact_quote, :answer_quote, :effect) do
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

  # The review transaction holds the owner and response locks before locking the finding.
  def self.record!(response, sections)
    sections.each do |key|
      review = response.ai_review.fetch(key)
      review.delete(EFFECT) if review.is_a?(Hash)
    end
    target = response.daily_exercise.finding_target
    return unless target.is_a?(Hash) && sections.include?(target["section_key"])

    key = target["section_key"]
    practice = accepted_practice(response, lock: true)
    return unless practice&.status == "scheduled"

    evidence = assessed(response, key, practice, target)
    return unless evidence

    response.ai_review.fetch(key)[EFFECT] = evidence.effect
    practice.update!(status: "resolved") if evidence.resolved?
  end

  def self.for(response, section)
    review = response.ai_review[section] if response.ai_review.is_a?(Hash)
    effect = review[EFFECT] if review.is_a?(Hash)
    return unless %w[resolved normal_retry pending].include?(effect)

    practice = accepted_practice(response, lock: false)
    return unless practice

    evidence = assessed(response, section, practice, response.daily_exercise.finding_target)
    evidence if evidence && evidence.effect == effect && (!evidence.resolved? || practice.status == "resolved")
  end

  def self.recent_for(user)
    user.daily_responses.submitted.joins(:daily_exercise).where("daily_exercises.plan_notes ? 'finding_target'")
      .where("jsonb_path_exists(ai_review, '$.*.finding_effect ? (@ == \"resolved\" || @ == \"normal_retry\")')")
      .preload(:daily_exercise).order(date: :desc, id: :desc).limit(RECENT_COUNT).filter_map do |response|
        target = response.daily_exercise.finding_target
        self.for(response, target["section_key"]) if target.is_a?(Hash)
      end
  end

  def self.normal_retry_required?(practice)
    return false unless practice.status == "scheduled" && practice.scheduled_at

    accepted = practice.acceptance_identity
    practice.source_response.user.daily_responses.submitted.joins(:daily_exercise)
      .where(daily_responses: { date: (practice.source_response.date.next_day).. })
      .where("daily_exercises.plan_notes @> ?", { "finding_acceptance" => accepted }.to_json)
      .where("daily_responses.ai_review -> ? ->> ? = ?", practice.section_key, EFFECT, "normal_retry").exists?
  end

  def self.accepted_practice(response, lock:)
    acceptance = response.daily_exercise.finding_acceptance
    return unless acceptance.is_a?(Hash) && acceptance["practice_id"].is_a?(Integer)

    practices = response.user.finding_practices.preload(source_response: %i[daily_exercise review_follow_up_sections])
    practices = practices.lock("FOR UPDATE OF finding_practices") if lock
    practice = practices.find_by(id: acceptance["practice_id"])
    practice if practice && practice.acceptance_identity.eql?(acceptance)
  end

  def self.assessed(response, section, practice, target)
    review = response.ai_review.fetch(section)
    return unless ReviewedSectionResults.current_rubric?(review) && review["ungradable"] != true
    return unless practice.source_response.date < response.date
    source = practice.current_source
    return unless source
    result = FindingTargetGrade.verified_result(response, section, target, source)
    return unless result

    assistance = adjustment(response.section_data(section))
    effect = if result["outcome"] != "addressed" || assistance == "unknown"
      "pending"
    elsif assistance == "simplified"
      "normal_retry"
    else
      "resolved"
    end
    Evidence.new(outcome: result["outcome"], assistance: assistance, source_response_id: source.response_id, source_date: practice.source_response.date,
      response_id: response.id, work_date: response.date, section_key: section, finding_text: source.finding_text, effect: effect,
      artifact_quote: result["artifact_quote"], answer_quote: result["answer_quote"])
  end

  def self.adjustment(data)
    return "unknown" unless KindDifficulty::LEVELS.include?(data["pitched_at"])

    mode = data["practice_adjustment"]
    return "simplified" if data["eased"] == true && mode == "simplified"
    return mode if %w[normal normal_retry support].include?(mode) && !data["eased"]

    "unknown"
  end
  private_class_method :accepted_practice, :assessed, :adjustment
end
