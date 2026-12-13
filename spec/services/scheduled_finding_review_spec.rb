require "rails_helper"

RSpec.describe "Scheduled finding review" do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "scheduled-grading@example.test") }
  let(:kind) { "code_review" }
  let(:earlier) { finding_source_response(user, date: Date.yesterday) }
  let(:source) { FindingSource.for(earlier, kind) }
  let(:practice) do
    FindingPractice.create!(source_response: earlier, status: "scheduled", scheduled_at: 1.hour.ago.floor(6),
      **source.to_h.slice(*FindingPractice::SOURCE_FIELDS))
  end
  let(:section) do
    { "concept" => "n_plus_one", "snippet" => "invoices.each { |item| notify(item.owner.name) }", "question" => "What happens as invoice count grows?",
      "pitched_at" => "mid_level", "practice_adjustment" => "normal_retry" }
  end
  let(:quote) { "notify(item.owner.name)" }
  let(:answer) { "Batching owner lookups avoids one database read for every invoice." }
  let(:target) { FindingJudgment.for(user, source).sidecar(section, quote) }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, section_order: [ kind ], problem_set: { kind => section },
      plan_notes: { "finding_target" => target,
        "finding_acceptance" => { "practice_id" => practice.id, "scheduled_at" => practice.scheduled_at.utc.iso8601(6) } })
  end
  let(:response) do
    user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current, answers: { kind => answer },
      concept_tags: { kind => "n_plus_one" }, section_ratings: { kind => "too_hard" })
  end
  let(:reviewer) { instance_double(AiService) }
  let(:outcome) { "addressed" }
  let(:review_options) { { finding_source: true, finding_target: target } }

  def run_review(&after_grading)
    expect(reviewer).to receive(:review_sections).with(user, exercise, response, sections: [ kind ], **review_options) do
      grade = { "rubric" => ReviewedSectionResults::RUBRIC_VERSION, "rating" => "developing", "missed" => [ "An unrelated problem was missed." ] }
      verdict = target.slice(*FindingTargetGrade::IDENTITY).merge("outcome" => outcome)
      verdict.merge!("artifact_quote" => quote, "answer_quote" => "Batching owner lookups") unless outcome == "insufficient_evidence"
      bound = FindingTargetGrade.for(user: user, exercise: exercise, response: response, section: kind, target: target)
      stored = FindingTargetGrade.apply(grade.merge("target_result" => verdict), bound)
      after_grading&.call(stored)
      { kind => { ok: true, review: stored } }
    end
    ResponseReview.new(response, user: user, reviewer: reviewer).call
  end

  it "resolves once on normal reasoning even when other misses and effort affect ordinary mastery" do
    expect(run_review.status).to eq(:ready)
    expect(practice.reload.status).to eq("resolved")
    expect(response.reload.ai_rating_for(kind)).to eq("developing")
    expect(response.mastery_application.fetch("processed_sections")).to eq([ kind ])
    evidence = FindingReviewEvidence.for(response, kind)
    expect(evidence).to have_attributes(resolved?: true, source_date: earlier.date, work_date: response.date,
      assistance: "normal_retry", artifact_quote: quote, answer_quote: "Batching owner lookups")
    expect(FindingReviewEvidence.recent_for(user)).to contain_exactly(evidence)
    expect(ResponseReview.new(response, user: user, reviewer: reviewer).call.status).to eq(:already_reviewed)
  end

  it "resolves the same way whatever help was recorded, and carries the help only for display" do
    response.update!(section_aids: { "sections" => { kind => { "hint" => true, "reference" => true, "duck_turns" => 2, "duck_cleared" => 1 } },
                                     "recorded" => true })
    expect(run_review.status).to eq(:ready)
    expect(practice.reload.status).to eq("resolved")
    expect(response.reload.ai_review.dig(kind, FindingReviewEvidence::EFFECT)).to eq("resolved")
    expect(FindingReviewEvidence.for(response, kind)).to have_attributes(resolved?: true)
    expect(FindingReviewEvidence.for(response, kind).aids).to have_attributes(recorded: true, hint?: true, reference?: true, duck?: true)
  end

  it "carries an old row's missing record as unrecorded" do
    run_review
    expect(FindingReviewEvidence.for(response.reload, kind).aids).to have_attributes(recorded: false, hint?: false, reference?: false, duck?: false)
    expect(FindingReviewEvidence.recent_for(user).sole.aids).to have_attributes(recorded: false)
  end

  it "preserves separate evidence from already delivered work and its historical result after an objection" do
    response
    contest_missed_claim(earlier)
    expect(run_review.status).to eq(:ready)
    expect(practice.reload.status).to eq("resolved")
    expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(resolved?: true, answer_quote: "Batching owner lookups")
    expect(FindingReviewEvidence.recent_for(user)).to be_empty
  end

  it "can credit normal reasoning with wording support and discloses that adjustment" do
    section["practice_adjustment"] = "support"
    run_review
    expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(resolved?: true, assistance: "support")
  end

  it "does not infer normal demand from absent or contradictory adjustment evidence" do
    section["eased"] = true
    run_review
    expect(practice.reload.status).to eq("scheduled")
    expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(resolved?: false, assistance: "unknown")
    expect(FindingReviewEvidence.recent_for(user)).to be_empty
  end

  it "commits neither a closure nor its receipt when storing ordinary mastery fails" do
    allow(ConceptMastery).to receive(:record_review!).and_raise(ActiveRecord::StatementInvalid, "fixture failure")
    expect { run_review }.to raise_error(ActiveRecord::StatementInvalid)
    expect(practice.reload.status).to eq("scheduled")
    expect(response.reload).not_to be_section_reviewed(kind)
  end

  it "keeps an already delivered accepted target from resolving after cancellation" do
    run_review { practice.update!(status: "cancelled") }
    expect(practice.reload.status).to eq("cancelled")
    expect(response.reload.ai_rating_for(kind)).to eq("developing")
    expect(FindingReviewEvidence.for(response, kind)).to be_nil
  end

  it "records eased success and keeps the same acceptance scheduled for ordinary demand" do
    section.merge!("practice_adjustment" => "simplified", "eased" => true)
    run_review
    expect(practice.reload.status).to eq("scheduled")
    expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to eq([ practice.finding_key ])
    expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(normal_retry?: true, resolved?: false, assistance: "simplified")
    practice.update!(status: "deferred")
    expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to be_empty
    practice.update!(status: "scheduled", scheduled_at: 1.minute.from_now)
    expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to be_empty
  end

  it "records a guided success and keeps the acceptance scheduled for an unguided retry" do
    section["support_mode"] = "guided"
    run_review
    expect(practice.reload.status).to eq("scheduled")
    expect(FindingReviewEvidence.for(response.reload, kind))
      .to have_attributes(assistance: "guided", effect: "normal_retry", normal_retry?: true, resolved?: false)
    expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to eq([ practice.finding_key ])
  end

  it "keeps the dated eased success in History and Progress after deferring and restoring the finding" do
    section.merge!("practice_adjustment" => "simplified", "eased" => true)
    run_review
    original = FindingReviewEvidence.for(response.reload, kind)
    expect(original).to have_attributes(normal_retry?: true, answer_quote: "Batching owner lookups")

    %w[defer schedule].each do |intent|
      input = { intent: intent, expected_state: FindingPractice.state_token(practice.reload), finding_key: source.finding_key, section_key: kind }
      expect(FindingPracticeAction.new(user: user, response_id: earlier.id, input: input).call).to eq(FindingPracticeAction::TARGET.fetch(intent).to_sym)
    end

    expect(FindingReviewEvidence.normal_retry_keys(user, [ practice.reload ])).to be_empty
    expect(FindingReviewEvidence.for(response.reload, kind)).to eq(original)
    expect(FindingReviewEvidence.recent_for(user)).to contain_exactly(original)

    response.update_column(:answers, { kind => "An answer with different evidence." })
    expect(FindingReviewEvidence.for(response.reload, kind)).to be_nil
    expect(FindingReviewEvidence.recent_for(user)).to be_empty
  end

  it "ignores a cancelled or replaced acceptance even if grading addressed it" do
    original_time = practice.scheduled_at
    run_review do
      practice.update!(status: "cancelled")
      practice.update!(status: "scheduled", scheduled_at: original_time + 1.second)
    end
    expect(practice.reload.status).to eq("scheduled")
    expect(response.reload.ai_review.fetch(kind)).to have_key("target_result")
    expect(FindingReviewEvidence.for(response, kind)).to be_nil
    expect(FindingReviewEvidence.recent_for(user)).to be_empty
  end

  it "rejects a substituted artifact or unsupported answer without affecting the rest of the review" do
    run_review do |stored|
      stored.fetch("target_result")["answer_quote"] = "The earlier source contained these words."
      stored["finding_effect"] = "resolved"
    end
    expect(practice.reload.status).to eq("scheduled")
    expect(response.reload.ai_rating_for(kind)).to eq("developing")
    expect(FindingReviewEvidence.for(response, kind)).to be_nil
    expect(FindingReviewEvidence.recent_for(user)).to be_empty
  end

  %w[missed insufficient_evidence].each do |verdict|
    context "with a #{verdict} result" do
      let(:outcome) { verdict }

      it "preserves the reviewed attempt and keeps the finding scheduled" do
        run_review
        expect(practice.reload.status).to eq("scheduled")
        expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(outcome: verdict, resolved?: false)
        expect(FindingReviewEvidence.recent_for(user)).to be_empty
      end
    end
  end

  context "with a missed result on a guided attempt" do
    let(:outcome) { "missed" }

    it "keeps the attempt pending and the finding scheduled" do
      section["support_mode"] = "guided"
      run_review
      expect(practice.reload.status).to eq("scheduled")
      expect(FindingReviewEvidence.for(response.reload, kind))
        .to have_attributes(assistance: "guided", effect: "pending", normal_retry?: false, resolved?: false)
      expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to be_empty
    end
  end

  context "with a System Design finding" do
    let(:kind) { "system_design" }
    let(:earlier) { finding_source_response(user, date: Date.yesterday, kind: kind) }
    let(:section) do
      { "concept" => "failure_recovery", "pitched_at" => "junior", "practice_adjustment" => "normal_retry", "support_mode" => "independent",
        "question" => "Design how each reading becomes a page.", "functional_requirements" => [ "Page once per incident.", "Log every reading." ],
        "constraints" => [ "The gateway resends a reading until it is acknowledged.", "A page goes out within two minutes." ] }
    end
    let(:quote) { "resends a reading until it is acknowledged" }
    let(:response) do
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current, answers: { kind => answer },
        concept_tags: { kind => "failure_recovery" }, section_ratings: { kind => "right_level" })
    end

    it "resolves the finding on an Independent section" do
      expect(run_review.status).to eq(:ready)
      expect(practice.reload.status).to eq("resolved")
      expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(resolved?: true, assistance: "normal_retry")
    end

    it "neither resolves nor records evidence from a Guided success, which is not mastery evidence, and asks for no new finding" do
      section["support_mode"] = "guided"
      review_options.delete(:finding_source)
      expect(run_review.status).to eq(:ready)
      expect(practice.reload.status).to eq("scheduled")
      expect(FindingReviewEvidence.for(response.reload, kind)).to be_nil
      expect(FindingReviewEvidence.normal_retry_keys(user, [ practice ])).to be_empty
    end
  end
  context "with a Debugging finding" do
    let(:kind) { "debugging" }
    let(:earlier) { finding_source_response(user, date: Date.yesterday, kind: kind) }
    let(:section) do
      { "concept" => "duplicate_side_effect", "pitched_at" => "mid_level", "practice_adjustment" => "normal_retry", "support_mode" => "independent",
        "question" => "What could cause this, and what would you check first?",
        "symptom" => "Ticket 88 sent the welcome email twice, four seconds apart, to the same address.",
        "answer_key" => { "stages" => [ { "evidence" => "The mailer job log shows one enqueue and one retry.", "prompt" => "What now?" } ] } }
    end
    let(:quote) { "sent the welcome email twice, four seconds apart" }
    let(:response) do
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current, answers: { kind => answer },
        concept_tags: { kind => "duplicate_side_effect" }, section_ratings: { kind => "right_level" })
    end

    it "resolves the finding on an Independent section" do
      expect(run_review.status).to eq(:ready)
      expect(practice.reload.status).to eq("resolved")
      expect(FindingReviewEvidence.for(response.reload, kind)).to have_attributes(resolved?: true, assistance: "normal_retry")
    end

    it "neither resolves nor records evidence from a Guided success, and asks for no new finding" do
      section["support_mode"] = "guided"
      review_options.delete(:finding_source)
      expect(run_review.status).to eq(:ready)
      expect(practice.reload.status).to eq("scheduled")
      expect(FindingReviewEvidence.for(response.reload, kind)).to be_nil
    end
  end
end
