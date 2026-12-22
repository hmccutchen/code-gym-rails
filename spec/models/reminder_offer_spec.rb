require "rails_helper"

RSpec.describe ReminderOffer do
  let(:today) { Date.new(2026, 12, 22) }
  let(:pattern) { ExerciseSection::Pattern }
  let(:rungs) { KindDifficulty.none.rungs(skill_level: "senior") }

  def reminder(kind, concept: "memoization", bucket: "ruby_rails", term: ("cache stampede" if kind == "term"), id: 1, expires_on: today + 5)
    { id: id, kind: kind, concept: concept, bucket: bucket, term: term, label: "Said something about #{concept}.", expires_on: expires_on }
  end

  let(:all_kinds) { [ reminder("term", id: 1), reminder("concept", id: 2), reminder("misconception", id: 3) ] }

  def adjusted(kind = pattern, **values)
    { kind.key => { mode: "normal", eased: false, lock_suppressed: false }.merge(values) }
  end

  def offer(reminders: all_kinds, kind: pattern, adjustments: adjusted(kind), **plan)
    described_class.for(reminders: reminders, language: "ruby_rails", kind_rungs: rungs, adjustments: adjustments,
                        plan: plan_for(selected_kinds: [ kind ], **plan))
  end

  def offered_kinds(...) = offer(...)&.entries&.pluck(:kind)

  it "names exactly the kinds a saved reminder can have" do
    expect(described_class::KINDS).to match_array(LearnerItem::KINDS)
  end

  describe "what a section on protected practice may read" do
    def assigned(concept: "memoization", bucket: "ruby_rails", reason: "reinforcement", mode: "normal", **extra)
      { assignments: { "pattern" => { concept: concept, bucket: bucket, reason: reason, mode: mode, kind: "pattern" } },
        adjustments: adjusted(concept: concept, bucket: bucket, mode: mode, **extra) }
    end

    it "offers everything on a section with no assigned concept" do
      expect(offered_kinds).to eq(%w[misconception concept term])
    end

    it "offers everything on a normal section assigned the same concept and bucket" do
      expect(offered_kinds(**assigned)).to eq(%w[misconception concept term])
      expect(offered_kinds(**assigned(reason: "drill"))).to eq(%w[misconception concept term])
    end

    it "offers only terms when the assigned concept or its bucket differs" do
      expect(offered_kinds(**assigned(concept: "service_objects"))).to eq(%w[term])
      expect(offered_kinds(**assigned(bucket: "javascript"))).to eq(%w[term])
    end

    %w[simplified support normal_retry].each do |mode|
      it "offers only terms on a #{mode} section" do
        expect(offered_kinds(**assigned(reason: mode, mode: mode))).to eq(%w[term])
      end
    end

    it "offers only terms when the section carries a review gap" do
      expect(offered_kinds(**assigned(gap: "Missed the stale entry.", lock_suppressed: true))).to eq(%w[term])
    end

    it "offers nothing on a retention check" do
      expect(offer(**assigned(reason: "retention"))).to be_nil
    end

    it "offers nothing on a section with a finding source" do
      expect(offer(finding_source: Struct.new(:section_key).new("pattern"))).to be_nil
    end
  end

  describe "a concept mastery is resting" do
    let(:resting) { all_kinds.map { |saved| saved.merge(paused: true) } }

    it "offers only its terms, on an open section, on its own concept and outside protected practice" do
      expect(offered_kinds(reminders: resting)).to eq(%w[term])
      expect(offered_kinds(reminders: resting, adjustments: adjusted(concept: "memoization", bucket: "ruby_rails"))).to eq(%w[term])
      expect(offered_kinds(reminders: resting, adjustments: nil)).to eq(%w[term])
    end

    it "still offers another concept's reminders" do
      expect(offer(reminders: resting + [ reminder("concept", concept: "caching", id: 9) ]).entries.pluck(:id)).to eq([ 9, 1 ])
    end
  end

  describe "what a section outside protected practice may read" do
    it "offers everything when the plan targets nothing" do
      expect(offered_kinds(adjustments: nil)).to eq(%w[misconception concept term])
    end

    it "offers only terms when the plan has an assigned objective" do
      expect(offered_kinds(adjustments: nil, reinforcement: [ { concept: "memoization", tier: "standard" } ])).to eq(%w[term])
    end

    it "offers nothing when a due check targets the section" do
      due = ConceptMastery.new(concept: "memoization", language: "ruby_rails")
      expect(offer(adjustments: nil, due_checks: [ due ])).to be_nil

      reminders = [ reminder("term", concept: "scope_creep", bucket: "plan_review") ]
      plan = { reminders: reminders, kind: ExerciseSection::PlanReview, adjustments: nil }
      expect(offer(**plan, due_checks: [ due ])).to be_present
      expect(offer(**plan, fourth_due_checks: [ due ])).to be_nil
    end
  end

  describe "the concepts the section can tag today" do
    it "leaves out another bucket's concept and one outside the section's own vocabulary" do
      expect(offer(reminders: [ reminder("term", bucket: "javascript") ])).to be_nil
      expect(offer(reminders: [ reminder("term", concept: "scope_creep", bucket: "plan_review") ])).to be_nil
    end

    it "reads the vocabulary of the day's code review mode, and offers a bug hunt nothing" do
      review = { kind: ExerciseSection::CodeReview, reminders: [ reminder("term", concept: "n_plus_one") ] }

      expect(offer(**review, code_review_mode: :application_code)).to be_present
      expect(offer(**review, code_review_mode: :schema_review)).to be_nil

      trap = BugHuntGotchas.for_language("ruby_rails").first
      hunted = review.merge(reminders: [ reminder("term", concept: trap.concept) ])
      expect(offer(**hunted, code_review_mode: :bug_hunt, code_review_gotcha: trap)).to be_nil
    end
  end

  it "is absent with no reminders, and on a plan with more than one section" do
    expect(offer(reminders: [])).to be_nil
    expect(offer(selected_kinds: [ pattern, ExerciseSection::Challenge ])).to be_nil
  end

  it "orders the assigned concept first, then misconception, concept and term, then the soonest to expire" do
    reminders = [
      reminder("term", id: 1, term: "late", expires_on: today + 9), reminder("term", id: 2, term: "soon", expires_on: today + 1),
      reminder("concept", id: 3, concept: "service_objects"), reminder("misconception", id: 4, concept: "caching"),
      reminder("term", id: 5, term: "own", concept: "service_objects", expires_on: today + 12)
    ]

    expect(offer(reminders: reminders).entries.pluck(:ref, :id)).to eq([ [ "R1", 4 ], [ "R2", 3 ], [ "R3", 2 ], [ "R4", 1 ], [ "R5", 5 ] ])

    own = adjusted(concept: "service_objects", bucket: "ruby_rails")
    expect(offer(reminders: reminders, adjustments: own).entries.pluck(:id)).to eq([ 3, 5, 2, 1 ])
  end

  describe "#used_in" do
    let(:reminders) do
      [ reminder("misconception", id: 1), reminder("concept", id: 2), reminder("term", id: 3, term: "cache stampede"),
        reminder("term", id: 4, term: "TTL"), reminder("term", id: 5, term: "C++") ]
    end
    let(:section) { { "concept" => "memoization", "question" => "How do you stop a Cache  Stampede when the ttl ends?", "scenario" => "A C++ service" } }
    let(:offered) { offer(reminders: reminders) }

    it "keeps the offered references the section delivers, at most one shaping reminder and two terms" do
      expect(offered.used_in(section, %w[R1 R3])).to eq(%w[R1 R3])
      expect(offered.used_in(section, %w[R2 R1 R3 R4 R5])).to eq(%w[R2 R3 R4])
    end

    it "ignores anything that is not an offered reference, and repeats" do
      expect(offered.used_in(section, [ "R3", "R3", "R9", 1, nil, { "ref" => "R1" }, "r1" ])).to eq(%w[R3])
      [ nil, "R1", { "R1" => true }, 3, [] ].each { |claim| expect(offered.used_in(section, claim)).to eq([]) }
      expect(offered.used_in(nil, %w[R1])).to eq([])
    end

    it "drops a misconception or concept claimed on a section with another concept" do
      expect(offered.used_in(section.merge("concept" => "service_objects"), %w[R1 R2])).to eq([])
    end

    it "drops a term the engineer would not read as a whole term" do
      expect(offered.used_in(section.merge("question" => "Set the ttl_seconds and the attl."), %w[R4])).to eq([])
      hidden = { "concept" => "memoization", "answer_key" => { "solution" => "Set a TTL." }, "source" => "TTL", "question" => "Why?" }
      expect(offered.used_in(hidden, %w[R4])).to eq([])
      expect(offered.used_in(hidden.merge("concept" => "TTL"), %w[R4])).to eq([])
    end

    it "counts a term in the scenario or the question, and nowhere else" do
      expect(offered.used_in({ "scenario" => "A TTL of an hour", "question" => "Why?" }, %w[R4])).to eq(%w[R4])
      expect(offered.used_in({ "scenario" => "A cache", "question" => "Why this TTL?" }, %w[R4])).to eq(%w[R4])

      { "title" => "Pick a TTL", "reference" => { "explanation" => "A TTL bounds staleness" }, "options" => [ "Raise the TTL" ],
        "snippet" => "TTL = 60", "teaching_note" => "Think about the TTL." }.each do |field, value|
        expect(offered.used_in({ "scenario" => "A cache", "question" => "Why?", field => value }, %w[R4])).to eq([]), field
      end
    end

    it "ignores a scenario or question that is not text" do
      expect(offered.used_in({ "scenario" => [ "TTL" ], "question" => nil }, %w[R4])).to eq([])
    end
  end

  it "reports how many it offered and the ids of the ones used" do
    use = offer.use(%w[R2 R3])

    expect(use).to have_attributes(offered: 3, ids: [ 2, 1 ])
  end
end
