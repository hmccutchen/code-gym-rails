require "rails_helper"

RSpec.describe "Scheduled finding practice", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:answer) { "Load the vendors together before iterating to avoid one query per item." }
  let(:quote) { "item.vendor.charges.count" }

  it "schedules a reviewed miss, serves it on a later starter, and credits that reasoning despite an unrelated miss" do
    user.update!(skill_level: "mid_level", section_kind_levels: { "code_review" => "mid_level" }, locked_section_kinds: [ "code_review" ])
    pin_code_review_mode(:application_code)
    login_as(user)
    original = nil
    source = nil
    travel_to(Time.utc(2026, 12, 7, 12)) do
      original = finding_source_response(user)
      source = FindingSource.for(original, "code_review")
      post response_finding_practice_path(original), params: { section_key: source.section_key, finding_key: source.finding_key,
        intent: "schedule", expected_state: FindingPractice.state_token(nil), return_to: "today" }
      expect(original.finding_practices.sole.status).to eq("scheduled")
    end
    frozen_source = original.reload.attributes.slice("answers", "ai_review", "mastery_application")
    draft = FakeService::EXERCISE_PROBLEM_SET.fetch("code_review").merge(
      "snippet" => "line_items.sum { |item| item.vendor.charges.count }", "concept" => "n_plus_one")
    grade = FakeService::REVIEW_SECTION.merge("rating" => "developing", "essential_gaps" => [ 0 ],
      "missed" => [ "You omitted the separate currency-conversion issue." ],
      "target_result" => { "finding_key" => source.finding_key, "criterion" => source.criterion,
        "criterion_version" => source.criterion_version, "outcome" => "addressed", "artifact_quote" => quote, "answer_quote" => answer })
    stub_const("FakeService::REPLIES", FakeService::REPLIES.merge(
      "generate_exercise" => { "code_review" => draft }.to_json,
      "judge_section" => { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote }.to_json,
      "review_response" => grade.to_json))
    travel_to(Time.utc(2026, 12, 8, 12)) do
      expect(RecallObjectives.for(user).map(&:finding_key)).to include(source.finding_key)
      GenerateDailyExercisesJob.perform_now(user_id: user.id)
      exercise = user.daily_exercises.find_by!(date: Date.current)
      expect(exercise.active_section_keys).to eq([ "code_review" ])
      expect(exercise.problem_set.dig("code_review", "snippet")).to include(quote)
      get root_path
      expect(Nokogiri::HTML(response.body).at_css('[data-section-fold="code_review"]').text).to include(I18n.t("finding_practices.scheduled_reason"))
      expect(response.body).not_to include(I18n.t("finding_practices.resource.lead"), learn_lesson_path(lesson: "reading_unfamiliar_code"), "#read-in-passes")
      post responses_path, params: { response: { answers: { code_review: answer }, section_ratings: { code_review: "right_level" },
        draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision, submit: "1" } }, as: :json
      saved = exercise.daily_response
      expect(saved).to be_submitted
      post review_response_path(saved)
      expect(saved.reload.ai_review.fetch("code_review")).to include("rating" => "developing",
        "target_result" => include("outcome" => "addressed", "finding_key" => source.finding_key))
      expect(original.finding_practices.sole.status).to eq("resolved")
      expect(RecallObjectives.for(user).map(&:finding_key)).not_to include(source.finding_key)
      receipt = saved.mastery_application
      expect(receipt).to be_present
      post review_response_path(saved)
      expect(saved.reload.mastery_application).to eq(receipt)
      expect(original.reload.attributes.slice(*frozen_source.keys)).to eq(frozen_source)
    end
  end
end
