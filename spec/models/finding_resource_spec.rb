require "rails_helper"

RSpec.describe FindingResource do
  let(:source_shape) { Struct.new(:criterion, :bucket, keyword_init: true) }

  def source(criterion, bucket) = source_shape.new(criterion: criterion, bucket: bucket)

  def pick(criterion, bucket: "ruby_rails", language: "ruby_rails", shown: [])
    described_class.for(source: source(criterion, bucket), user: User.new(language: language), shown_concepts: shown)
  end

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

    it "gives every criterion a resource in each bucket its kind records into" do
      FindingCriterion::ALL.each do |criterion|
        (ConceptBucket::SPECIAL_BUCKETS.values + DailyExercise::LANGUAGES).each do |bucket|
          next unless ConceptBucket.records_into?(criterion.kind, bucket)

          expect(pick(criterion.id, bucket: bucket, language: "mixed")).to be_present, "#{criterion.id} in #{bucket}"
        end
      end
    end
  end

  it "links an N+1 finding to its concept page when the review shows no short version of it" do
    expect(pick("per_parent_association_query")).to have_attributes(type: :concept, bucket: "ruby_rails", concept: "n_plus_one")
  end

  it "falls back to the lesson section when the review's short version already shows that concept" do
    resource = pick("per_parent_association_query", shown: [ %w[n_plus_one ruby_rails] ])
    expect(resource).to have_attributes(type: :lesson, lesson: "reading_unfamiliar_code", heading: "Read in passes")
  end

  it "keeps the concept when the short version shows the same concept for another bucket" do
    expect(pick("per_parent_association_query", shown: [ %w[n_plus_one javascript] ]).type).to eq(:concept)
  end

  it "skips a concept whose bucket the learner's language does not serve" do
    resource = pick("per_parent_association_query", language: "javascript")
    expect(resource).to have_attributes(type: :lesson, lesson: "reading_unfamiliar_code")
  end

  it "skips a concept its bucket's vocabulary does not hold" do
    expect(pick("per_parent_association_query", bucket: "javascript", language: "javascript").type).to eq(:lesson)
  end

  it "links a System Design finding to its section of the design lesson" do
    resource = pick("unhandled_stated_failure", bucket: "system_design")
    expect(resource).to have_attributes(type: :lesson, lesson: "designing_from_requirements", heading: "The mental model")
  end

  it "links a Debugging finding to its section of the debugging lesson" do
    resource = pick("config_source_unchecked", bucket: "debugging")
    expect(resource).to have_attributes(type: :lesson, lesson: "debugging_from_symptoms", heading: "Common mistakes")
  end

  it "falls back to the recognition guide on Learn when every earlier candidate is shown" do
    shown = [ %w[array_mutation_pitfalls ruby_rails], %w[spotting_unstated_assumptions ruby_rails] ]
    resource = pick("mutating_caller_input", shown: shown)
    expect(resource).to have_attributes(type: :recognition, group_key: "silent_correctness", bucket: "ruby_rails",
      learn_group: "silent_correctness")
  end

  it "anchors a language-independent bucket's guide on its single core block" do
    stub_const("#{described_class}::CANDIDATES", { "unhandled_stated_failure" => [ described_class.recognition("system_design") ] })
    resource = pick("unhandled_stated_failure", bucket: "system_design")
    expect(resource).to have_attributes(type: :recognition, group_key: "system_design", bucket: "system_design", learn_group: ConceptGroup::CORE)
  end

  it "returns nil when no candidate qualifies" do
    shown = [ %w[array_mutation_pitfalls javascript], %w[spotting_unstated_assumptions javascript] ]
    stub_const("RecognitionGuide::GROUP_KEYS", RecognitionGuide::GROUP_KEYS - [ "silent_correctness" ])
    expect(pick("mutating_caller_input", bucket: "javascript", language: "javascript", shown: shown)).to be_nil
  end

  it "returns nil for a criterion with no row" do
    expect(pick("no_such_criterion")).to be_nil
  end

  it "returns nil for a lesson section that no longer exists" do
    stub_const("#{described_class}::CANDIDATES", { "unhandled_stated_failure" => [ described_class.lesson("designing_from_requirements", "Gone") ] })
    expect(pick("unhandled_stated_failure", bucket: "system_design")).to be_nil
  end
end
