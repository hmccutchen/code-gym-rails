require "rails_helper"

RSpec.describe DailyResponse, "draft ratings", type: :model do
  let(:exercise) do
    DailyExercise.new(id: 123, language: "ruby_rails", section_order: %w[code_review challenge],
      problem_set: { "code_review" => { "question" => "q" }, "challenge" => { "question" => "q" } })
  end
  let(:response) do
    described_class.new(daily_exercise: exercise, section_ratings: { "code_review" => "too_easy", "challenge" => "too_hard" })
  end

  describe ".draft_rating_value?" do
    it "accepts each self rating and an explicit null" do
      [ *DailyResponse::SELF_RATINGS, nil ].each { |value| expect(described_class.draft_rating_value?(value)).to be(true) }
    end

    it "refuses anything else" do
      [ "", "bogus", false, [], {} ].each { |value| expect(described_class.draft_rating_value?(value)).to be(false) }
    end
  end

  describe "#assign_draft_ratings" do
    it "keeps a rating whose key is missing from the incoming map" do
      response.assign_draft_ratings({ "challenge" => "right_level" })

      expect(response.section_ratings).to eq("code_review" => "too_easy", "challenge" => "right_level")
    end

    it "clears a rating on an explicit null" do
      response.assign_draft_ratings({ "code_review" => nil })

      expect(response.section_ratings).to eq("challenge" => "too_hard")
    end

    it "ignores an invalid token instead of treating it as a clear" do
      [ "", "bogus", false ].each { |invalid| response.assign_draft_ratings({ "code_review" => invalid }) }

      expect(response.section_ratings).to eq("code_review" => "too_easy", "challenge" => "too_hard")
    end

    it "ignores a section outside the set's active sections" do
      response.assign_draft_ratings({ "architecture" => "too_hard" })

      expect(response.section_ratings.keys).to contain_exactly("code_review", "challenge")
    end

    it "treats no incoming map as no change" do
      response.assign_draft_ratings(nil)

      expect(response.section_ratings).to eq("code_review" => "too_easy", "challenge" => "too_hard")
    end

    it "leaves a stored submission's ratings unchanged" do
      response.submitted_at = 1.hour.ago
      response.clear_changes_information

      response.assign_draft_ratings({ "code_review" => nil, "challenge" => "right_level" })

      expect(response.section_ratings).to eq("code_review" => "too_easy", "challenge" => "too_hard")
    end

    it "still accepts ratings on the save that submits the draft" do
      response.submitted_at = Time.current

      response.assign_draft_ratings({ "code_review" => "right_level" })

      expect(response.section_ratings["code_review"]).to eq("right_level")
    end
  end
end
