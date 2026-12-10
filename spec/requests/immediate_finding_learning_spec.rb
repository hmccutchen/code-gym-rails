require "rails_helper"

RSpec.describe "Learning from an immediate finding attempt", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:answer) { "Fetch the vendors in one batch before iterating to avoid a query for every item." }
  let(:quote) { "item.vendor.charges.count" }

  def record_original_review
    original = travel_to(1.day.ago) { finding_source_response(user) }
    user.with_lock do
      original.with_lock do
        ConceptMastery.record_review!(original, sections: %w[code_review], previous_review_keys: [], apply_session_countdown: true)
        original.save!
      end
    end
    original
  end

  def fake_transport(source)
    task = FakeService::EXERCISE_PROBLEM_SET.fetch("code_review").merge(
      "snippet" => "line_items.sum { |item| item.vendor.charges.count }", "concept" => source.concept,
      "question" => "How does this job behave as invoices grow? Explain one change you would make.")
    result = { "finding_key" => source.finding_key, "criterion" => source.criterion, "criterion_version" => source.criterion_version,
      "outcome" => "addressed", "artifact_quote" => quote, "answer_quote" => answer }
    stub_const("FakeService::REPLIES", FakeService::REPLIES.merge(
      "generate_exercise" => { "code_review" => task }.to_json,
      "judge_section" => { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote }.to_json,
      "review_response" => { "target_result" => result }.to_json))
  end

  it "can generate, judge and assess a complete attempt using the built-in local provider" do
    original = record_original_review
    source = FindingSource.for(original, "code_review")
    login_as(user)
    post response_finding_practice_attempt_path(original), params: { section_key: source.section_key, finding_key: source.finding_key }
    attempt = user.finding_practice_attempts.sole
    expect(attempt.status).to eq("ready")
    patch finding_practice_attempt_path(attempt), params: { answer: answer }
    expect(attempt.reload).to have_attributes(status: "completed", answer: answer, result: include("outcome" => "insufficient_evidence"))
    follow_redirect!
    expect(response.body).to include(attempt.result.fetch("feedback"))
  end

  it "compares the two cited answers on Progress for a verified cued application" do
    original = record_original_review
    source = FindingSource.for(original, "code_review")
    fake_transport(source)
    login_as(user)
    post response_finding_practice_attempt_path(original), params: { section_key: source.section_key, finding_key: source.finding_key }
    attempt = user.finding_practice_attempts.sole
    patch finding_practice_attempt_path(attempt), params: { answer: answer }
    attempt.touch(time: 2.days.from_now)

    get progress_path
    card = Nokogiri::HTML(response.body).at_css(".finding-immediate-result")
    expect(card).to be_present
    expect(card.css("q").map(&:text)).to eq([ source.answer_quote, answer ])
    expect(card.text).to include("cued attempt", source.finding_text, I18n.l(original.date, format: :long),
      I18n.l(attempt.created_at.in_time_zone(user.effective_time_zone).to_date, format: :long))
    expect(card.css("a").map { |link| link["href"] }).to contain_exactly(history_path(review: original.id), finding_practice_attempt_path(attempt))

    expect(FindingPracticeAttempt.recent_addressed_for(create_fake_provider_user)).to be_empty

    contest_missed_claim(original)
    get progress_path
    expect(Nokogiri::HTML(response.body).css(".finding-immediate-result")).to be_empty
    expect(attempt.reload.result.fetch("outcome")).to eq("addressed")
  end

  it "omits an addressed result whose quote cannot be verified against the frozen answer" do
    original = record_original_review
    source = FindingSource.for(original, "code_review")
    fake_transport(source)
    login_as(user)
    post response_finding_practice_attempt_path(original), params: { section_key: source.section_key, finding_key: source.finding_key }
    attempt = user.finding_practice_attempts.sole
    patch finding_practice_attempt_path(attempt), params: { answer: answer }
    attempt.reload.update_column(:result, attempt.result.merge("answer_quote" => "A different answer."))

    get progress_path
    expect(Nokogiri::HTML(response.body).css(".finding-immediate-result")).to be_empty
  end

  [
    [ :generate_judged_exercise, ProviderError::AuthenticationError, "Check the key in Setup." ],
    [ :grade_immediate_finding, ProviderError::BillingError, "Add credit or raise the limit with Gemini" ],
    [ :grade_immediate_finding, SetupError, "any selected AI model in Settings." ]
  ].each do |operation, failure, guidance|
    it "shows safe #{failure.name} guidance after #{operation} fails" do
      original = record_original_review
      source = FindingSource.for(original, "code_review")
      login_as(user)
      submitted = operation == :grade_immediate_finding
      start_params = { section_key: source.section_key, finding_key: source.finding_key }
      post response_finding_practice_attempt_path(original), params: start_params if submitted
      service = instance_double(AiService)
      error = failure.new("private-provider-diagnostic")
      error.provider = "gemini" if error.is_a?(ProviderError)
      allow(AiService).to receive(:for).with(user).and_return(service)
      allow(service).to receive(operation).and_raise(error)
      user.record_generation_failure!(ProviderError::TimeoutError.new)
      daily_state = user.reload.generation_failure_snapshot
      if submitted
        patch finding_practice_attempt_path(user.finding_practice_attempts.sole), params: { answer: answer }
      else
        post response_finding_practice_attempt_path(original), params: start_params
      end
      attempt = user.finding_practice_attempts.sole
      expect(response).to redirect_to(finding_practice_attempt_path(attempt))
      follow_redirect!
      page = Nokogiri::HTML(response.body)
      expect(page.text).to include(guidance)
      expect(page.text).not_to include(error.message)
      expect(attempt).to have_attributes(status: submitted ? "grading_failed" : "generation_failed", answer: submitted ? answer : nil)
      expect(user.reload.generation_failure_snapshot).to eq(daily_state)
      expect(user.generation_account_failures).to eq(0)
    end
  end

  it "preserves the reviewed work and scheduled verification when a cued answer addresses the finding" do
    user.update!(skill_level: "mid_level", section_kind_levels: { "code_review" => "mid_level" }, locked_section_kinds: [ "code_review" ])
    original = record_original_review
    source = FindingSource.for(original, "code_review")
    fake_transport(source)
    login_as(user)
    post response_finding_practice_path(original), params: { intent: "schedule", section_key: source.section_key,
      finding_key: source.finding_key, expected_state: "unsaved" }
    practice = original.finding_practices.sole
    acceptance = practice.acceptance_identity
    expect(RecallObjectives.for(user).map(&:finding_key)).to include(source.finding_key)
    expect(original.mastery_application).to be_present
    source_record = original.reload.attributes
    source_exercise = original.daily_exercise.reload.attributes
    mastery = user.concept_masteries.order(:id).map(&:attributes)
    expect(mastery).to be_present
    streak = user.current_streak

    post response_finding_practice_attempt_path(original), params: { section_key: source.section_key, finding_key: source.finding_key }
    attempt = FindingPracticeAttempt.find_by!(finding_practice_id: practice.id)
    expect(attempt.status).to eq("ready")
    get finding_practice_attempt_path(attempt)
    expect(Nokogiri::HTML(response.body).text).to include(quote)
    patch finding_practice_attempt_path(attempt), params: { answer: answer }
    expect(attempt.reload).to have_attributes(status: "completed", answer: answer, result: include("outcome" => "addressed"))
    get finding_practice_attempt_path(attempt)
    expect(response.body).to include(answer)

    expect(practice.reload).to have_attributes(status: "scheduled", acceptance_identity: acceptance)
    expect(RecallObjectives.for(user).map(&:finding_key)).to include(source.finding_key)
    expect(user.daily_exercises.sole.attributes).to eq(source_exercise)
    expect(user.daily_responses.sole.attributes).to eq(source_record)
    expect(user.concept_masteries.order(:id).map(&:attributes)).to eq(mastery)
    expect(user.reload.current_streak).to eq(streak)
    expect(user.level_suggestion_events).to be_empty
  end
end
