require "rails_helper"

RSpec.describe GenerationFailureHelper, type: :helper do
  describe "#regeneration_failure_line" do
    let(:user) { create_user_with_key }

    before { freeze_time }

    def line_for(source, dated)
      attrs = { last_generation_error_date: Date.current, last_generation_error: "Out of tokens" }
      attrs[:last_generation_failure] = "short_rate_limit" if source == :provider
      user.assign_attributes(attrs)
      helper.regeneration_failure_line(user, DailyExercise.new(date: dated))
    end

    {
      [ :provider, 0 ] => "the new set wasn't generated",
      [ :provider, -1 ] => "nothing was generated",
      [ :legacy, 0 ] => "Couldn't generate a new set: Out of tokens",
      [ :legacy, -1 ] => "Couldn't generate today's set: Out of tokens"
    }.each do |(source, days_from_today), wording|
      it "words a #{source} failure beside a set dated #{days_from_today.zero? ? 'today' : 'before today'}" do
        expect(line_for(source, Date.current + days_from_today)).to include(wording)
      end
    end
  end

  describe "#review_failure" do
    let(:user) { create_user_with_key }
    let(:failed_at) { 1.minute.ago.change(usec: 0) }

    def response_with(review_error)
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } })
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                                   answers: { "code_review" => "a" * 20 },
                                   review_errors: { "code_review" => review_error.merge("at" => failed_at.iso8601) })
    end

    def sentence_for(kind)
      ProviderFailureText.new(kind, provider: user.provider, surface: :review, failed_at: failed_at,
                              zone: user.effective_time_zone).full
    end

    it "words a stored failure by its kind" do
      expect(helper.review_failure(response_with("kind" => "short_rate_limit")).full).to eq(sentence_for("short_rate_limit"))
    end

    it "words a row with no kind as other, whatever older field it carries" do
      sentence = helper.review_failure(response_with("code" => "rate_limit")).full

      expect(sentence).to eq(sentence_for("other"))
      expect(sentence).not_to eq(sentence_for("short_rate_limit"))
    end
  end
end
