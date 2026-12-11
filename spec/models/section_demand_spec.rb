require "rails_helper"

RSpec.describe SectionDemand do
  # Every shape ingest has ever written for these three stamps, plus what a reader can meet in a broken row.
  let(:shapes) do
    rungs = [ nil, *KindDifficulty::LEVELS ]
    rungs.product([ nil, true ], [ nil, "normal", "normal_retry", "support", "simplified" ]).map do |rung, eased, adjustment|
      { "question" => "q", "pitched_at" => rung, "eased" => eased, "practice_adjustment" => adjustment }.compact
    end
  end

  describe ".reduced?" do
    it "matches the old eased test on every stored shape" do
      shapes.each do |section|
        expect(described_class.reduced?(section)).to eq(section["eased"] == true), section.inspect
      end
    end

    it "treats a guided section as reduced" do
      expect(described_class.reduced?({ "pitched_at" => "senior", "support_mode" => "guided" })).to be(true)
      expect(described_class.reduced?({ "pitched_at" => "senior", "support_mode" => "independent" })).to be(false)
    end

    it "reads anything that is not a section as not reduced" do
      [ nil, "text", [] ].each { |value| expect(described_class.reduced?(value)).to be(false) }
    end
  end

  describe ".normal?" do
    it "matches the old pitched-and-not-eased test on every stored shape" do
      shapes.each do |section|
        old = KindDifficulty::LEVELS.include?(section["pitched_at"]) && !section["eased"]
        expect(described_class.normal?(section)).to eq(old), section.inspect
      end
    end

    it "is false for a guided section, whatever its rung" do
      KindDifficulty::LEVELS.each do |rung|
        expect(described_class.normal?({ "pitched_at" => rung, "support_mode" => "guided" })).to be(false)
        expect(described_class.normal?({ "pitched_at" => rung, "support_mode" => "independent" })).to be(true)
      end
    end

    it "is false without a known rung" do
      [ nil, "", "expert" ].each { |rung| expect(described_class.normal?({ "pitched_at" => rung })).to be(false) }
      expect(described_class.normal?(nil)).to be(false)
    end
  end

  describe "readers" do
    let(:user) { User.create!(email: "section-demand-readers@example.com") }

    def reviewed(section_overrides, days_ago:)
      exercise = DailyExercise.create!(user: user, date: days_ago.days.ago.to_date, generated_at: Time.current,
        problem_set: { "code_review" => { "question" => "q", "concept" => "memoization", "pitched_at" => "senior" }.merge(section_overrides) },
        section_order: %w[code_review])
      DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { "code_review" => "An answer with substance" }, section_ratings: { "code_review" => "right_level" },
        concept_tags: { "code_review" => "memoization" },
        ai_review: { "code_review" => { "rating" => "solid", "correct" => "c", "rubric" => ReviewedSectionResults::RUBRIC_VERSION } })
    end

    it "keeps a guided section out of the rung ledger, level suggestions and the competency gate's grades" do
      guided = reviewed({ "support_mode" => "guided" }, days_ago: 3)
      normal = reviewed({}, days_ago: 4)

      expect(RungLedger.new([ guided ]).held("memoization", guided.daily_exercise.language)).to be_nil
      expect(RungLedger.new([ normal ]).held("memoization", normal.daily_exercise.language)).to eq("senior")
      expect(ReviewedSectionResults.for(guided)).to be_empty
      expect(ReviewedSectionResults.for(normal)).not_to be_empty
      expect(ReviewedSectionResults.for(guided, include_eased: true).map(&:eased)).to eq([ true ])
    end
  end
end
