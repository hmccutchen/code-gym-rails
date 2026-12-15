# Pure over responses given newest first, and never compares to today, so time alone changes no answer.
class RungLedger
  RESPONSE_COLUMNS = %i[id daily_exercise_id date submitted_at answers concept_tags section_ratings ai_review].freeze
  Source = Data.define(:response_id, :section_keys, :date, :rung)

  # Exercises load whole because their problem_set holds the rungs.
  def self.for(user)
    new(user.daily_responses.submitted.with_ai_ratings_only(*RESPONSE_COLUMNS).preload(:daily_exercise).order(date: :desc))
  end

  def initialize(responses)
    @verdicts = {}
    @sources = {}
    responses.each { |response| record(response) }
  end

  def held(concept, bucket)
    KindDifficulty::LEVELS.reverse.find { |rung| @verdicts[[ concept, bucket, rung ]] }
  end

  # Every verdict above the held rung failed to hold, or that rung would be the held one.
  def developing_toward(concept, bucket)
    held_rung = held(concept, bucket)
    above = held_rung ? KindDifficulty::LEVELS.drop(KindDifficulty::LEVELS.index(held_rung) + 1) : KindDifficulty::LEVELS
    above.first if above.any? { |rung| @verdicts.key?([ concept, bucket, rung ]) }
  end

  def sources(concept, bucket)
    held_rung = held(concept, bucket)
    rungs = held_rung ? KindDifficulty::LEVELS.drop(KindDifficulty::LEVELS.index(held_rung)) : KindDifficulty::LEVELS
    rungs.filter_map { |rung| @sources[[ concept, bucket, rung ]] }
  end

  private

  # First sighting wins, because responses arrive newest first.
  def record(response)
    attempts(response).each do |key, sections|
      next if @verdicts.key?(key)

      @verdicts[key] = sections.all? { |section| response.self_rating_favorable?(section) && response.ai_rating_favorable?(section) }
      @sources[key] = Source.new(response_id: response.id, section_keys: sections.freeze, date: response.date, rung: key.last)
    end
  end

  # The day's sections grouped under the (concept, bucket, rung) each attempted.
  def attempts(response)
    return {} unless response.concept_tags.is_a?(Hash)

    exercise = response.daily_exercise
    response.concept_tags.slice(*response.assessed_sections).each_with_object(Hash.new { |h, k| h[k] = [] }) do |(section, concept), grouped|
      next if concept.blank? || concept == "other"

      data = exercise.problem_set[section]
      next unless SectionDemand.normal?(data)
      next unless ExerciseSection.for(section).mastery_evidence?(data)

      grouped[[ concept, ConceptBucket.for(section, exercise.language), data["pitched_at"] ]] << section
    end
  end
end
