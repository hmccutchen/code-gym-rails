# Design notes: docs/code-notes/app/models/finding_resource.md
class FindingResource < Data.define(:type, :lesson, :heading, :bucket, :concept, :group_key, :group)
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
    "unrequested_behavior_change" => [ lesson(READING, "Read in passes") ],
    "mutating_caller_input" => [ concept("array_mutation_pitfalls"), concept("spotting_unstated_assumptions"), recognition("silent_correctness") ],
    "requirement_without_owner" => [ lesson(DESIGNING, "Questions to ask yourself") ],
    "unconnected_parts" => [ lesson(DESIGNING, "The mental model") ],
    "undefined_boundary" => [ lesson(DESIGNING, "The mental model") ],
    "shared_state_without_owner" => [ lesson(DESIGNING, "Common mistakes") ],
    "storage_misses_stated_need" => [ lesson(DESIGNING, "Questions to ask yourself") ],
    "unhandled_stated_failure" => [ lesson(DESIGNING, "The mental model") ],
    "operating_limit_ignored" => [ lesson(DESIGNING, "Common mistakes") ],
    "boundary_not_tested" => [ lesson(DEBUGGING, "The mental model") ],
    "repeat_not_ruled_out" => [ lesson(DEBUGGING, "The mental model") ],
    "simultaneous_miss_ignored" => [ lesson(DEBUGGING, "The mental model") ],
    "waiting_not_traced" => [ lesson(DEBUGGING, "The mental model") ],
    "config_source_unchecked" => [ lesson(DEBUGGING, "Common mistakes") ],
    "limit_not_measured" => [ lesson(DEBUGGING, "The mental model") ],
    "input_not_inspected" => [ lesson(DEBUGGING, "The mental model") ],
    "dependency_not_isolated" => [ lesson(DEBUGGING, "Questions to ask yourself") ]
  }.freeze

  # written and shown hold [concept, bucket] pairs: the learner's write-ups, and those the review's short versions render.
  def self.for(criterion:, bucket:, language:, written:, shown:)
    served = ConceptBucket.slice_for(language)
    unshown = written.to_set - shown.to_set
    CANDIDATES.fetch(criterion.to_s, []).lazy.filter_map { |candidate| resolve(candidate, bucket, served, unshown) }.first
  end

  def self.resolve(candidate, bucket, served, unshown)
    case candidate.type
    when :lesson
      new(type: :lesson, lesson: candidate.key, heading: candidate.heading, bucket: nil, concept: nil, group_key: nil, group: nil) if
        LearnLessons.section?(candidate.key, candidate.heading)
    when :concept
      new(type: :concept, lesson: nil, heading: nil, bucket: bucket, concept: candidate.key, group_key: nil, group: nil) if
        served.include?(bucket) && ConceptBucket.vocabulary_for(bucket).include?(candidate.key) && unshown.include?([ candidate.key, bucket ])
    when :recognition
      group = learn_block(bucket, candidate.key) if served.include?(bucket)
      new(type: :recognition, lesson: nil, heading: nil, bucket: bucket, concept: nil, group_key: candidate.key, group: group) if group
    end
  end
  private_class_method :resolve

  def self.learn_block(bucket, group_key)
    ConceptGroup.grouped(ConceptBucket.vocabulary_for(bucket)).map(&:first)
                .find { |group| RecognitionGuide.key_for(bucket, group) == group_key }
  end
  private_class_method :learn_block
end
