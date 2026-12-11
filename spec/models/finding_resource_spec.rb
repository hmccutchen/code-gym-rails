require "rails_helper"

RSpec.describe FindingResource do
  def pick(criterion, bucket: "ruby_rails", language: "ruby_rails", written: [], shown: [])
    described_class.for(criterion: criterion, bucket: bucket, language: language, written: written, shown: shown)
  end

  def every_concept_in(bucket) = ConceptBucket.vocabulary_for(bucket).map { |concept| [ concept, bucket ] }

  describe "the table" do
    it "has a row for every finding criterion and none for a criterion that does not exist" do
      expect(described_class::CANDIDATES.keys).to match_array(FindingCriterion::ALL.map(&:id))
      expect(described_class::CANDIDATES.values).to all(be_present)
    end

    it "names only lesson sections that exist" do
      lessons = described_class::CANDIDATES.values.flatten.select { |candidate| candidate.type == :lesson }
      expect(lessons).to be_present
      lessons.each do |candidate|
        expect(LearnLessons.section?(candidate.key, candidate.heading)).to be(true), "#{candidate.key}: #{candidate.heading}"
      end
    end

    it "names only concepts a bucket the criterion's kind records into holds" do
      FindingCriterion::ALL.each do |criterion|
        described_class::CANDIDATES.fetch(criterion.id).select { |candidate| candidate.type == :concept }.each do |candidate|
          buckets = ConceptBucket::SPECIAL_BUCKETS.values + DailyExercise::LANGUAGES
          holding = buckets.select do |bucket|
            ConceptBucket.records_into?(criterion.kind, bucket) && ConceptBucket.vocabulary_for(bucket).include?(candidate.key)
          end
          expect(holding).to be_present, "#{criterion.id}: #{candidate.key}"
        end
      end
    end

    it "names only recognition groups that have a guide on Learn" do
      groups = described_class::CANDIDATES.values.flatten.select { |candidate| candidate.type == :recognition }
      expect(groups.map(&:key) - RecognitionGuide::GROUP_KEYS).to eq([])
    end

    it "lists only candidates some review a learner can have picks" do
      unreachable = FindingCriterion::ALL.flat_map do |criterion|
        buckets = (ConceptBucket::SPECIAL_BUCKETS.values + DailyExercise::LANGUAGES).select { |bucket| ConceptBucket.records_into?(criterion.kind, bucket) }
        picked = buckets.product(User::LANGUAGES).flat_map do |bucket, language|
          concepts = described_class::CANDIDATES.fetch(criterion.id).select { |candidate| candidate.type == :concept }
            .map { |candidate| [ candidate.key, bucket ] }
          subsets = (0..concepts.size).flat_map { |count| concepts.combination(count).to_a }
          subsets.product(subsets).map do |written, shown|
            pick(criterion.id, bucket: bucket, language: language, written: written, shown: shown)
          end
        end
        keys = picked.compact.map { |resource| [ resource.type, resource.lesson || resource.concept || resource.group_key, resource.heading ] }
        described_class::CANDIDATES.fetch(criterion.id).reject { |candidate| keys.include?(candidate.to_h.values) }
          .map { |candidate| "#{criterion.id}: #{candidate.type} #{candidate.key}" }
      end
      expect(unreachable).to be_empty, "#{unreachable.size} unreachable:\n#{unreachable.join("\n")}"
    end

    it "gives every criterion a resource in each bucket its kind records into" do
      FindingCriterion::ALL.each do |criterion|
        (ConceptBucket::SPECIAL_BUCKETS.values + DailyExercise::LANGUAGES).each do |bucket|
          next unless ConceptBucket.records_into?(criterion.kind, bucket)

          expect(pick(criterion.id, bucket: bucket, language: "mixed")).to be_present, "#{criterion.id} in #{bucket} with nothing written"
        end
      end
    end
  end

  it "links an N+1 finding to its concept page once the learner has written it and no short version shows it" do
    resource = pick("per_parent_association_query", written: [ %w[n_plus_one ruby_rails] ])
    expect(resource).to have_attributes(type: :concept, bucket: "ruby_rails", concept: "n_plus_one")
  end

  it "skips a concept page the learner has not written" do
    resource = pick("per_parent_association_query", written: [ %w[n_plus_one javascript], %w[transaction_safety ruby_rails] ])
    expect(resource).to have_attributes(type: :lesson, lesson: "reading_unfamiliar_code", heading: "Read in passes")
  end

  it "falls back to the lesson section when the review's short version already shows that concept" do
    resource = pick("per_parent_association_query", written: [ %w[n_plus_one ruby_rails] ], shown: [ %w[n_plus_one ruby_rails] ])
    expect(resource).to have_attributes(type: :lesson, lesson: "reading_unfamiliar_code", heading: "Read in passes")
  end

  it "keeps the concept when the short version shows the same concept for another bucket" do
    resource = pick("per_parent_association_query", written: [ %w[n_plus_one ruby_rails] ], shown: [ %w[n_plus_one javascript] ])
    expect(resource.type).to eq(:concept)
  end

  it "skips a written concept whose bucket the learner's language does not serve" do
    resource = pick("per_parent_association_query", language: "javascript", written: [ %w[n_plus_one ruby_rails] ])
    expect(resource).to have_attributes(type: :lesson, lesson: "reading_unfamiliar_code")
  end

  it "skips a concept its bucket's vocabulary does not hold" do
    resource = pick("per_parent_association_query", bucket: "javascript", language: "javascript", written: every_concept_in("javascript") + [ %w[n_plus_one javascript] ])
    expect(resource.type).to eq(:lesson)
  end

  it "links a System Design finding to its section of the design lesson" do
    resource = pick("unhandled_stated_failure", bucket: "system_design")
    expect(resource).to have_attributes(type: :lesson, lesson: "designing_from_requirements", heading: "The mental model")
  end

  it "links a Debugging finding to its section of the debugging lesson" do
    resource = pick("config_source_unchecked", bucket: "debugging")
    expect(resource).to have_attributes(type: :lesson, lesson: "debugging_from_symptoms", heading: "Common mistakes")
  end

  it "takes the second concept when the first is unwritten" do
    resource = pick("mutating_caller_input", written: [ %w[spotting_unstated_assumptions ruby_rails] ])
    expect(resource).to have_attributes(type: :concept, concept: "spotting_unstated_assumptions", bucket: "ruby_rails")
  end

  it "falls back to the recognition guide's block on Learn when neither concept page qualifies" do
    resource = pick("mutating_caller_input", written: [ %w[array_mutation_pitfalls ruby_rails] ], shown: [ %w[array_mutation_pitfalls ruby_rails] ])
    expect(resource).to have_attributes(type: :recognition, group_key: "silent_correctness", bucket: "ruby_rails", group: "silent_correctness")
  end

  it "finds the recognition block in every language bucket, written or not" do
    DailyExercise::LANGUAGES.each do |bucket|
      expect(pick("mutating_caller_input", bucket: bucket, language: bucket)).to have_attributes(type: :recognition, bucket: bucket), bucket
    end
  end

  it "returns nil when the recognition block's bucket is not served and no concept qualifies" do
    expect(pick("mutating_caller_input", bucket: "javascript", language: "ruby_rails")).to be_nil
  end

  it "returns nil for a criterion with no row" do
    expect(pick("no_such_criterion")).to be_nil
  end

  it "returns nil for a lesson section that no longer exists" do
    stub_const("#{described_class}::CANDIDATES", { "unhandled_stated_failure" => [ described_class.lesson("designing_from_requirements", "Gone") ] })
    expect(pick("unhandled_stated_failure", bucket: "system_design")).to be_nil
  end
end
