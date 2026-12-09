require "rails_helper"

RSpec.describe "Planning after a learner corrects a difficulty rating", type: :request do
  let(:user) { create_fake_provider_user }

  it "uses the correction for new plans and keeps the submitted review, mastery and delivered work intact" do
    login_as(user)
    reviewed = travel_to(Time.utc(2026, 12, 7, 12)) do
      exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
        section_order: %w[code_review], problem_set: FakeService::EXERCISE_PROBLEM_SET.slice("code_review"))
      post responses_path, params: { response: { answers: { code_review: "Calculate the totals in one query and reuse them." },
        section_ratings: { code_review: "right_level" }, draft_scope: exercise.draft_scope,
        manifest_revision: exercise.manifest_revision, submit: "1" } }, as: :json
      submission = exercise.reload.daily_response
      post review_response_path(submission)
      submission.reload
    end
    expect(reviewed.ai_rating_for("code_review")).to eq("solid")
    expect(reviewed.mastery_application).to be_present
    original = reviewed.attributes.slice("answers", "section_ratings", "ai_review", "mastery_application")
    mastery = user.concept_masteries.order(:id).map(&:attributes)
    expect(mastery).to be_present

    travel_to(Time.utc(2026, 12, 8, 12)) do
      GenerateDailyExercisesJob.perform_now(user_id: user.id)
      delivered = user.daily_exercises.find_by!(date: Date.current)
      saved_set = delivered.attributes
      captured = PracticeGeneration.capture(user, date: Date.tomorrow)
      expect(captured.dig(:evidence, :struggle, "code_review")).to be(false)

      correction = { section: "code_review", rating: "too_hard", expected_revision_id: 0, return_to: "history" }
      expect do
        2.times { post response_section_rating_revisions_path(reviewed), params: correction }
      end.not_to change(ApiUsage, :count)

      expect(SectionRatingRevision.where(daily_response_id: reviewed.id).count).to eq(1)
      expect(reviewed.reload.attributes.slice(*original.keys)).to eq(original)
      expect(user.concept_masteries.reload.order(:id).map(&:attributes)).to eq(mastery)
      expect(delivered.reload.attributes).to eq(saved_set)
      expect(captured.dig(:evidence, :struggle, "code_review")).to be(false)
      fresh = PracticeGeneration.capture(user, date: Date.tomorrow)
      expect(fresh.dig(:evidence, :struggle, "code_review")).to be(true)
      expect(user.recent_performance.sole.fetch(:sections).sole).to include(self_rating: "too_hard", ai_rating: "solid")
    end
  end
end
