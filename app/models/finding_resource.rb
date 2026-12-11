# Design notes: docs/code-notes/app/models/finding_resource.md
class FindingResource < Data.define(:type, :lesson, :heading, :bucket, :concept, :group_key)
  Candidate = Data.define(:type, :key, :heading)

  def self.lesson(key, heading) = Candidate.new(type: :lesson, key: key, heading: heading)
  def self.concept(key) = Candidate.new(type: :concept, key: key, heading: nil)
  def self.recognition(group_key) = Candidate.new(type: :recognition, key: group_key, heading: nil)

  READING = "reading_unfamiliar_code".freeze
  DESIGNING = "designing_from_requirements".freeze
  DEBUGGING = "debugging_from_symptoms".freeze

  CANDIDATES = {
    "per_parent_association_query" => [ concept("n_plus_one"), lesson(READING, "Read in passes") ],
    "committing_partial_writes" => [ concept("transaction_safety"), lesson(READING, "Read in passes") ],
    "unrequested_behavior_change" => [ lesson(READING, "Read in passes"), concept("silent_behavior_change"), recognition("plan_review") ],
    "mutating_caller_input" => [ concept("array_mutation_pitfalls"), concept("spotting_unstated_assumptions"), recognition("silent_correctness") ],
    "requirement_without_owner" => [ lesson(DESIGNING, "Questions to ask yourself"), recognition("system_design") ],
    "unconnected_parts" => [ lesson(DESIGNING, "The mental model"), recognition("system_design") ],
    "undefined_boundary" => [ lesson(DESIGNING, "The mental model"), recognition("system_design") ],
    "shared_state_without_owner" => [ lesson(DESIGNING, "Common mistakes"), recognition("system_design") ],
    "storage_misses_stated_need" => [ lesson(DESIGNING, "Questions to ask yourself"), recognition("system_design") ],
    "unhandled_stated_failure" => [ lesson(DESIGNING, "The mental model"), recognition("system_design") ],
    "operating_limit_ignored" => [ lesson(DESIGNING, "Common mistakes"), recognition("system_design") ],
    "boundary_not_tested" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "repeat_not_ruled_out" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "simultaneous_miss_ignored" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "waiting_not_traced" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "config_source_unchecked" => [ lesson(DEBUGGING, "Common mistakes"), recognition("debugging") ],
    "limit_not_measured" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "input_not_inspected" => [ lesson(DEBUGGING, "The mental model"), recognition("debugging") ],
    "dependency_not_isolated" => [ lesson(DEBUGGING, "Questions to ask yourself"), recognition("debugging") ]
  }.freeze

  # shown_concepts holds the [concept, bucket] pairs the review's short version already renders for this section.
  def self.for(source:, user:, shown_concepts:)
    served = ConceptBucket.slice_for(user.language)
    shown = shown_concepts.to_set
    CANDIDATES.fetch(source.criterion.to_s, []).each do |candidate|
      resource = resolve(candidate, source.bucket, served)
      return resource if resource && !shown.include?([ resource.concept, resource.bucket ])
    end
    nil
  end

  def self.resolve(candidate, source_bucket, served)
    case candidate.type
    when :lesson
      new(type: :lesson, lesson: candidate.key, heading: candidate.heading, bucket: nil, concept: nil, group_key: nil) if
        LearnLessons.section?(candidate.key, candidate.heading)
    when :concept
      new(type: :concept, lesson: nil, heading: nil, bucket: source_bucket, concept: candidate.key, group_key: nil) if
        served.include?(source_bucket) && ConceptBucket.vocabulary_for(source_bucket).include?(candidate.key)
    when :recognition
      bucket = ConceptBucket::LANGUAGE_INDEPENDENT.include?(candidate.key) ? candidate.key : source_bucket
      resource = new(type: :recognition, lesson: nil, heading: nil, bucket: bucket, concept: nil, group_key: candidate.key)
      resource if RecognitionGuide::GROUP_KEYS.include?(candidate.key) && served.include?(bucket) && resource.on_learn?
    end
  end
  private_class_method :resolve

  def learn_group = ConceptBucket::LANGUAGE_INDEPENDENT.include?(group_key) ? ConceptGroup::CORE : group_key

  def on_learn?
    ConceptGroup.grouped(ConceptBucket.vocabulary_for(bucket)).any? { |group, _concepts| group == learn_group }
  end
end
