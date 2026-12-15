require "rails_helper"

RSpec.describe "Debugging in progression and completion" do
  include ActiveSupport::Testing::TimeHelpers
  include AuthHelpers

  let(:user) { create_user_with_key }
  let(:concept) { ConceptVocabulary::DEBUGGING_CONCEPTS.first }
  let(:today) { Date.new(2026, 10, 14) }

  before { travel_to(Time.utc(2026, 10, 14, 12)) }

  def debugging_day(days_ago, mode:, rung: "junior", ai: "solid", self_rating: "right_level", concept: self.concept)
    date = today - days_ago
    exercise = DailyExercise.create!(user: user, date: date, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[debugging],
      problem_set: { "debugging" => { "question" => "q", "symptom" => "s", "concept" => concept, "pitched_at" => rung, "support_mode" => mode } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: date, submitted_at: Time.current, section_aids: { "sections" => {}, "recorded" => true },
      answers: { "debugging" => "a" * 20 }, section_ratings: { "debugging" => self_rating },
      concept_tags: { "debugging" => concept },
      ai_review: { "debugging" => { "rating" => ai, "correct" => "c", "rubric" => ReviewedSectionResults::RUBRIC_VERSION } })
  end

  describe KindDifficulty do
    it "targets Debugging like any offered kind" do
      difficulty = described_class.new(levels: { "debugging" => "senior" }, locked: [ "debugging" ])

      expect(difficulty.level_for(ExerciseSection::Debugging)).to eq("senior")
      expect(difficulty.locked?(ExerciseSection::Debugging)).to be(true)
      expect(difficulty.rungs(skill_level: "junior")).to include("debugging" => "senior")
    end

    it "reads an Independent section as normal demand and a Guided one as reduced" do
      expect(SectionDemand.normal?({ "pitched_at" => "mid_level", "support_mode" => "independent" })).to be(true)
      expect(SectionDemand.reduced?({ "pitched_at" => "mid_level", "support_mode" => "guided" })).to be(true)
    end
  end

  describe LevelSuggestion::Evidence do
    it "counts an Independent Debugging section as evidence" do
      debugging_day(1, mode: "independent")

      expect(described_class.for(user).results.fetch("debugging").sole)
        .to have_attributes(level: "junior", ai_rating: "solid", concept: concept, bucket: "debugging")
    end

    it "leaves out a Guided Debugging section" do
      debugging_day(1, mode: "guided")

      expect(described_class.for(user).results).to eq({})
    end

    it "lets five favourable Independent days propose a step up and Guided days add nothing" do
      (1..5).each { |days_ago| debugging_day(days_ago, mode: "independent", concept: ConceptVocabulary::DEBUGGING_CONCEPTS[days_ago % 2]) }
      (6..9).each { |days_ago| debugging_day(days_ago, mode: "guided") }
      results = described_class.for(user).results

      expect(results.fetch("debugging").size).to eq(5)
      proposal = LevelSuggestion.proposal(levels: { "debugging" => "junior" }, locked: [], results: results, cutoffs: {}, today: today)
      expect(proposal.steps.map { |step| [ step.kind, step.to ] }).to eq([ %w[debugging mid_level] ])
    end

    it "proposes nothing from Guided days alone" do
      (1..5).each { |days_ago| debugging_day(days_ago, mode: "guided") }
      results = described_class.for(user).results

      expect(LevelSuggestion.proposal(levels: { "debugging" => "junior" }, locked: [], results: results, cutoffs: {}, today: today)).to be_nil
    end
  end

  describe RungLedger do
    it "holds the rung of an Independent Debugging attempt under the Debugging bucket" do
      response = debugging_day(1, mode: "independent", rung: "senior")

      expect(described_class.new([ response ]).held(concept, "debugging")).to eq("senior")
    end

    it "holds nothing from a Guided attempt" do
      response = debugging_day(1, mode: "guided", rung: "senior")

      expect(described_class.new([ response ]).held(concept, "debugging")).to be_nil
    end
  end

  describe ConceptMastery do
    def mastery_row = user.concept_masteries.find_by(concept: concept, language: "debugging")

    it "records an Independent review on the concept's row" do
      response = debugging_day(1, mode: "independent")
      apply_mastery_review!(response, sections: %w[debugging], apply_session_countdown: true)

      expect(mastery_row).to have_attributes(last_rating: "solid")
    end

    it "records nothing for a Guided review" do
      response = debugging_day(1, mode: "guided")
      apply_mastery_review!(response, sections: %w[debugging], apply_session_countdown: true)

      expect(mastery_row).to be_nil
      expect(response.mastery_tag("debugging")).to be_nil
    end
  end

  describe "completion and workload" do
    it "counts a Guided answer as answered and submittable, though it is not mastery evidence" do
      response = debugging_day(1, mode: "guided")

      expect(response.answered_sections).to eq(%w[debugging])
      expect(response.assessed_sections).to eq(%w[debugging])
      expect(response.mastery_evidence?("debugging")).to be(false)
      expect(response.submit_blocker).to be_nil
    end

    it "keeps a Guided section in the day's delivered kinds but out of its planning hosts" do
      debugging_day(2, mode: "guided")
      debugging_day(3, mode: "independent")

      guided, independent = user.recent_exercise_history(limit: 5)

      expect(guided.delivered_section_keys).to eq(%w[debugging])
      expect(guided.planning_host_keys).to eq([])
      expect(independent.delivered_section_keys).to eq(%w[debugging])
      expect(independent.planning_host_keys).to eq(%w[debugging])
    end
  end
end
