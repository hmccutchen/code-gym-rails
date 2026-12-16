require "rails_helper"

RSpec.describe "Scheduled finding generation" do
  include AuthHelpers
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let!(:response) { finding_source_response(user, date: Date.yesterday) }
  let(:source) { FindingSource.for(response, "code_review") }
  let(:practice) do
    FindingPractice.create!(source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(
      source_response: response, status: "scheduled", scheduled_at: 1.minute.ago))
  end
  let(:service) { FakeService.new("fake-key") }
  let(:snippet) { "line_items.sum { |item| item.vendor.charges.count }" }
  let(:quote) { "item.vendor.charges.count" }
  let(:verdict) { { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote } }
  let(:calls) { [] }

  before do
    stub_const("FakeService::EXERCISE_PROBLEM_SET", FakeService::EXERCISE_PROBLEM_SET.deep_merge("design_comparison" => { "concept" => "n_plus_one" }))
    pin_code_review_mode(:application_code)
    allow(service).to receive(:fresh_service).and_return(service)
    allow(service).to receive(:call).and_wrap_original do |original, request|
      calls << request
      targeted = request.sensitive? || request.prompt.include?(FindingCriterion.find(source.criterion, version: 1).description)
      next original.call(request) unless targeted

      data = if request.purpose == "judge_section"
        verdict
      else
        { "code_review" => { "snippet" => snippet, "question" => "Explain the query growth as this report gains items.",
          "concept" => "n_plus_one", "scenario" => "A supplier charges report." } }
      end
      { text: data.to_json, input_tokens: 0, output_tokens: 0, model: "fake", cache_read_tokens: 0, cache_write_tokens: 0 }
    end
  end

  def capture = PracticeGeneration.capture(user, date: Date.current)
  def generate(context) = service.generate_judged_exercise(user, language: "ruby_rails", schedule_context: context)

  def commit(context, judged)
    PracticeGeneration.commit_new(user, context: context, judged: judged, language: "ruby_rails", drafted_by: service)
  end

  it "binds only the kept final starter to the exact captured acceptance and leaves the finding scheduled" do
    practice
    context = capture
    judged = generate(context)
    expect(calls.map(&:purpose)).to eq(%w[generate_exercise judge_section])
    expect(calls.last.sensitive?).to be(true)
    exercise = commit(context, judged).exercise.reload
    expect(exercise.finding_target).to eq(judged.finding_target)
    expect(exercise.finding_target).to include("finding_key" => source.finding_key, "artifact_quote" => quote,
      "artifact_digest" => FindingCriterion.digest(exercise.problem_set.fetch("code_review")))
    expect(exercise.finding_acceptance).to eq("practice_id" => practice.id, "scheduled_at" => practice.reload.scheduled_at.utc.iso8601(6))
    expect(practice.status).to eq("scheduled")
    expect(PracticeGeneration.capture(user, date: Date.tomorrow).fetch(:scheduled_findings)).to eq([ source ])
  end

  context "when automatic PR Review selection would take the Code Review day" do
    before do
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")
      practice
    end

    ExerciseSection::CodeReview.standing_variants.map(&:key).each do |type|
      it "plants the finding as one application code file with no excerpt under a standing #{type}" do
        user.update!(skill_level: "senior", section_kind_variants: { "code_review" => type })
        judged = generate(capture)

        expect(judged.finding_target).to include("finding_key" => source.finding_key)
        expect(judged.plan).to have_attributes(code_review_mode: :application_code, code_review_files: :single,
          code_review_source: nil, pr_review_target: nil)
      end
    end

    it "plants the finding for an automatic junior, whose Guided default rolls no PR Review, and makes the section Independent" do
      judged = generate(capture)

      expect(judged.finding_target).to include("finding_key" => source.finding_key)
      expect(judged.plan).to have_attributes(code_review_files: :single, pr_review_target: nil)
      expect(judged.plan.support_modes).to eq("code_review" => "independent")
    end

    it "leaves the finding waiting for an automatic learner past junior, whose review is Independent" do
      user.update!(skill_level: "mid_level")
      judged = generate(capture)

      expect(judged.finding_target).to be_nil
      expect(judged.plan.finding_source).to be_nil
    end
  end

  it "leaves an already captured ordinary set alone when the learner accepts a finding during generation" do
    context = capture
    practice
    exercise = commit(context, generate(context)).exercise
    expect(calls.none?(&:sensitive?)).to be(true)
    expect(exercise.finding_target).to be_nil
    expect(exercise.finding_acceptance).to be_nil
    expect(PracticeGeneration.capture(user, date: Date.tomorrow).fetch(:scheduled_findings)).to eq([ source ])
  end

  it "keeps a judged set without applying its old target after cancellation and reacceptance" do
    practice
    context = capture
    judged = generate(context)
    expect(judged.finding_target).to be_present
    practice.update!(status: "cancelled")
    practice.update!(status: "scheduled", scheduled_at: Time.current)
    exercise = commit(context, judged).exercise.reload
    expect(exercise.problem_set).to eq(judged.problem_set)
    expect(exercise.finding_target).to be_nil
    expect(exercise.finding_acceptance).to be_nil
  end

  it "discards an in-flight targeted set if the learner contests its original claim, even after cancelling it" do
    practice
    context = capture
    judged = generate(context)
    expect(judged.finding_target).to be_present
    contest_missed_claim(response)
    expect(capture.fetch(:scheduled_findings)).to be_empty
    expect(practice.reload.status).to eq("scheduled")
    practice.update!(status: "cancelled")
    expect(commit(context, judged).status).to eq(:superseded)
    expect(user.daily_exercises.where(date: Date.current)).not_to exist
  end

  it "uses ordinary judging if the source is withdrawn between capture and dispatch" do
    practice
    context = capture
    expect(context.fetch(:scheduled_findings)).to eq([ source ])
    response.update!(ai_review: response.ai_review.deep_merge("code_review" => { "ungradable" => true }))
    judged = generate(context)
    expect(calls.map(&:purpose)).to eq(%w[generate_exercise judge_section])
    expect(calls.last.sensitive?).to be(false)
    expect(commit(context, judged).exercise.finding_target).to be_nil
  end

  context "when the blind judge rejects the targeted exercise" do
    let(:verdict) { { "status" => "reject" } }

    it "delivers nothing, leaving the accepted target eligible" do
      practice
      context = capture
      expect { generate(context) }.to raise_error(ProviderError::AllSectionsRejectedError)
      expect(user.daily_exercises.where(date: Date.current)).not_to exist
      expect(capture.fetch(:scheduled_findings)).to eq([ source ])
    end
  end

  it "rejects an artifact changed after judgment" do
    practice
    context = capture
    judged = generate(context)
    expect(judged.finding_target).to be_present
    changed = judged.problem_set.deep_dup
    changed.fetch("code_review")["question"] = "A different question featuring the same snippet"
    expect(commit(context, judged.with(problem_set: changed)).status).to eq(:superseded)
    expect(user.daily_exercises.where(date: Date.current)).not_to exist
  end

  %i[missing_assignment different_concept practice_instead].each do |invalid|
    it "keeps ordinary content without spending maintenance for #{invalid}" do
      practice
      context = capture
      judged = generate(context)
      key = judged.problem_set.keys.sole
      notes = judged.plan_notes.deep_dup
      notes["finding_maintenance"] = source.finding_key
      assignment = notes.dig("practice_schedule", "assignments", key)
      assignment["reason"] = "retention" unless invalid == :practice_instead
      notes["practice_schedule"]["assignments"].delete(key) if invalid == :missing_assignment
      set = judged.problem_set.deep_dup
      set.fetch(key)["concept"] = "memoization" if invalid == :different_concept
      result = commit(context, judged.with(problem_set: set, plan_notes: notes, finding_target: nil))
      expect(result.status).to eq(:saved)
      expect(result.exercise.plan_notes).not_to have_key("finding_maintenance")
    end
  end

  it "counts owed maintenance again after a delivered target goes unanswered" do
    practice
    baseline = capture
    maintenance = generate(baseline)
    notes = maintenance.plan_notes.deep_dup
    notes["finding_maintenance"] = source.finding_key
    notes.dig("practice_schedule", "assignments", "code_review")["reason"] = "retention"
    first = commit(baseline, maintenance.with(plan_notes: notes, finding_target: nil))
    expect(first.exercise.plan_notes["finding_maintenance"]).to eq(practice.acceptance_identity.merge("finding_key" => source.finding_key))

    next_day = PracticeGeneration.capture(user, date: Date.tomorrow)
    expect(next_day.fetch(:served_finding_maintenance)).to eq([ source.finding_key ])
    second = commit(next_day, generate(next_day))
    expect(second.exercise.finding_target).to be_present
    later = PracticeGeneration.capture(user, date: Date.tomorrow + 1.day)
    expect(later.fetch(:scheduled_findings)).to eq([ source ])
    expect(later.fetch(:served_finding_maintenance)).to be_empty
  end

  it "credits maintenance to the new acceptance even when cancellation and restore happen in the same clock tick" do
    freeze_time do
      practice.update!(scheduled_at: Time.current)
      practice.update!(status: "cancelled")
      practice.accept_for_practice!
      context = capture
      maintenance = generate(context)
      notes = maintenance.plan_notes.deep_dup
      notes["finding_maintenance"] = source.finding_key
      notes.dig("practice_schedule", "assignments", "code_review")["reason"] = "retention"
      expect(commit(context, maintenance.with(plan_notes: notes, finding_target: nil)).status).to eq(:saved)
      next_day = PracticeGeneration.capture(user, date: Date.tomorrow)
      expect(next_day.fetch(:served_finding_maintenance)).to eq([ source.finding_key ])

      practice.update!(status: "cancelled")
      practice.accept_for_practice!
      expect(PracticeGeneration.capture(user, date: Date.tomorrow).fetch(:served_finding_maintenance)).to be_empty
    end
  end

  it "appends the one-off kind while keeping its starter's original judged target and acceptance" do
    practice
    context = capture
    exercise = commit(context, generate(context)).exercise
    target = exercise.finding_target.deep_dup
    acceptance = exercise.finding_acceptance.deep_dup
    kind = ExerciseAddition.available_kinds(user, exercise).first.key
    addition = exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: kind, draft_scope: exercise.draft_scope,
      date: exercise.date, status: "running", claimed_at: Time.current)
    appended = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    expect(appended.fetch(:scheduled_findings, [])).to be_empty
    judged = generate(appended)
    expect(judged.finding_target).to be_nil
    result = PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at, context: appended,
      judged: judged, drafted_by: service)
    expect(result.status).to eq(:saved)
    expect(exercise.reload.active_section_keys).to eq([ "code_review", kind ])
    expect(exercise.finding_target).to eq(target)
    expect(exercise.finding_acceptance).to eq(acceptance)
  end

  it "clears the current target on Start over and allows a later automatic starter to offer it again" do
    practice
    context = capture
    exercise = commit(context, generate(context)).exercise
    expect(exercise.finding_target).to be_present
    claim = exercise.claim_regenerating!
    replacement = PracticeGeneration.capture(user, date: exercise.date, replacing: exercise)
    expect(replacement.fetch(:scheduled_findings, [])).to be_empty
    result = PracticeGeneration.commit_replacement(user, exercise: exercise, claim: claim, context: replacement,
      judged: generate(replacement), drafted_by: service)
    expect(result.status).to eq(:saved)
    expect(exercise.reload.finding_target).to be_nil
    expect(exercise.finding_acceptance).to be_nil
    expect(PracticeGeneration.capture(user, date: Date.tomorrow).fetch(:scheduled_findings)).to eq([ source ])
  end
end
