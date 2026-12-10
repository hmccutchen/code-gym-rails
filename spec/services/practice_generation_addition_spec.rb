require "rails_helper"

RSpec.describe "Practice generation additions" do
  include AuthHelpers
  include LiveSolveHelpers
  include LegacyPracticeNotes

  let(:user) { create_fake_provider_user }
  let(:service) { FakeService.new("fake-key") }

  def initial
    context = PracticeGeneration.capture(user, date: Date.current)
    judged = service.generate_judged_exercise(user, language: "ruby_rails", schedule_context: context)
    PracticeGeneration.commit_new(user, context: context, judged: judged, language: "ruby_rails", drafted_by: service).exercise
  end

  def start_addition(exercise)
    kind = (KindPreferences.offered_to(user).map(&:key) - exercise.active_section_keys).first
    exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: kind, draft_scope: exercise.draft_scope,
      date: Date.current, status: "running", claimed_at: Time.current)
  end

  context "with an explicitly requested PR review" do
    let(:exercise) do
      user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Find the pattern." } })
    end
    let(:operation) do
      exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "code_review", requested_variant: "pr_review",
        draft_scope: exercise.draft_scope, date: exercise.date, status: "running", claimed_at: Time.current)
    end
    let(:capture) { PracticeGeneration.capture_addition(user, addition: operation, claim: operation.claimed_at) }

    before { user.update!(skill_level: "mid_level") }

    it "freezes the stored variant and rechecks eligibility before capture, at any Code Review rung" do
      expect(capture).to include(requested_kind: "code_review", requested_variant: "pr_review")
      user.update!(section_kind_levels: { "code_review" => "senior" }, locked_section_kinds: %w[code_review])
      expect(PracticeGeneration.capture_addition(user, addition: operation, claim: operation.claimed_at))
        .to include(requested_variant: "pr_review")
      exercise.update!(language: "javascript")
      expect(PracticeGeneration.capture_addition(user, addition: operation, claim: operation.claimed_at)).to be_nil
    end

    it "refuses an ordinary Code Review result even when the generation context matches" do
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture)
      generic = judged.with(problem_set: { "code_review" => { "question" => "An ordinary review." } })
      expect(PracticeGeneration.commit_append(user, addition: operation, claim: operation.claimed_at,
        context: capture, judged: generic, drafted_by: service).status).to eq(:superseded)
      expect(exercise.reload.active_section_keys).to eq(%w[pattern])
      expect(operation.reload.status).to eq("running")
    end
  end

  context "with an explicitly requested Code Review type" do
    let(:exercise) do
      user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Find the pattern." } })
    end
    let(:operation) do
      exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "code_review", requested_variant: "test_file",
        draft_scope: exercise.draft_scope, date: exercise.date, status: "running", claimed_at: Time.current)
    end
    let(:capture) { PracticeGeneration.capture_addition(user, addition: operation, claim: operation.claimed_at) }

    def append(judged)
      PracticeGeneration.commit_append(user, addition: operation, claim: operation.claimed_at,
        context: capture, judged: judged, drafted_by: service)
    end

    it "appends the review planned as that type" do
      expect(capture).to include(requested_kind: "code_review", requested_variant: "test_file")
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture)
      expect(judged.plan).to have_attributes(code_review_mode: :test_file, code_review_files: :single)

      expect(append(judged).status).to eq(:saved)
      expect(exercise.reload.active_section_keys).to eq(%w[pattern code_review])
      expect(operation.reload.status).to eq("succeeded")
    end

    it "refuses a review planned as another type, or one whose plan is unknown" do
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture)

      expect(append(judged.with(plan: judged.plan.with(code_review_mode: :application_code))).status).to eq(:superseded)
      expect(append(judged.with(plan: nil)).status).to eq(:superseded)
      expect(exercise.reload.active_section_keys).to eq(%w[pattern])
      expect(operation.reload.status).to eq("running")
    end
  end

  context "with an explicitly requested Bug Hunt" do
    let(:exercise) do
      user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Find the pattern." } })
    end
    let(:operation) do
      exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "code_review", requested_variant: "bug_hunt",
        draft_scope: exercise.draft_scope, date: exercise.date, status: "running", claimed_at: Time.current)
    end
    let(:capture) { PracticeGeneration.capture_addition(user, addition: operation, claim: operation.claimed_at) }
    let(:trap) { BugHuntGotchas.find("rb_memo_falsy") }
    let(:bug_hunt_section) do
      { "concept" => trap.concept, "question" => "What is wrong and how would you fix it?",
        "purpose" => "Cache the enabled flag, including false, after the first lookup.",
        "snippet" => "def enabled?\n  @enabled ||= lookup_enabled\nend" }
    end

    before do
      allow(BugHuntGotchas).to receive(:pick).and_return(trap)
      allow(FakeService).to receive(:exercise_problem_set).and_return(FakeService::EXERCISE_PROBLEM_SET.merge("code_review" => bug_hunt_section))
    end

    def append(judged)
      PracticeGeneration.commit_append(user, addition: operation, claim: operation.claimed_at,
        context: capture, judged: judged, drafted_by: service)
    end

    it "appends a judged Bug Hunt with its trap and leaves the starter untouched" do
      expect(capture).to include(requested_kind: "code_review", requested_variant: "bug_hunt")
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture)

      expect(append(judged).status).to eq(:saved)
      expect(exercise.reload.active_section_keys).to eq(%w[pattern code_review])
      expect(exercise.problem_set.fetch("pattern")).to eq("question" => "Find the pattern.")
      expect(exercise.problem_set.fetch("code_review")).to include("purpose" => bug_hunt_section.fetch("purpose"))
      expect(exercise.plan_notes).to include("bug_hunt" => trap.id)
      expect(operation.reload.status).to eq("succeeded")
    end

    it "refuses a judged section that is not a Bug Hunt" do
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture)
      ordinary = judged.problem_set.fetch("code_review").except("purpose")

      expect(append(judged.with(problem_set: { "code_review" => ordinary })).status).to eq(:superseded)
      expect(exercise.reload.active_section_keys).to eq(%w[pattern])
      expect(operation.reload.status).to eq("running")
    end

    it "fails the draft rather than planning an untrapped Bug Hunt when no trap can be picked" do
      allow(BugHuntGotchas).to receive(:pick).and_return(nil)

      expect { service.generate_judged_exercise(user, language: exercise.language, schedule_context: capture) }
        .to raise_error(ArgumentError, /gotcha/)
    end
  end

  it "appends exactly the requested kind without replacing draft state or advancing the initial schedule" do
    pin_code_review_mode(:application_code)
    exercise = initial
    original = exercise.attributes.deep_dup
    response = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
      answers: { exercise.active_section_keys.first => "My answer" }, section_ratings: { exercise.active_section_keys.first => "right_level" })
    response_before = response.attributes.deep_dup
    addition = start_addition(exercise)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)
    expect(judged.problem_set.keys).to eq([ addition.kind ])

    result = PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
      context: context, judged: judged, drafted_by: service)

    expect(result.status).to eq(:saved)
    exercise.reload
    expect(exercise.problem_set.slice(*original.fetch("problem_set").keys)).to eq(original.fetch("problem_set"))
    expect(exercise.active_section_keys).to eq(original.fetch("section_order") + [ addition.kind ])
    expect(exercise.generated_at).to eq(original.fetch("generated_at"))
    expect(response.reload.attributes).to eq(response_before)
    expect(exercise.draft_scope).to eq(addition.draft_scope)
    expect(exercise.practice_schedule.except("continuation")).to eq(original.dig("plan_notes", "practice_schedule").except("continuation"))
    expect(exercise.plan_notes).not_to have_key("additions")
    expect(addition.reload.status).to eq("succeeded")
    expect(PracticeGeneration.commit_append(user, addition: addition, claim: context.fetch(:addition_claim),
      context: context, judged: judged, drafted_by: service).status).to eq(:superseded)
  end

  {
    "the same key is saved again" => ->(user) { user.store_api_key(user.api_key, provider: user.provider); user.save! },
    "a legacy writer changes the key" => ->(user) { user.update!(api_keys: { user.provider => "different-key" }) }
  }.each do |description, change|
    it "refuses to append when #{description}" do
      exercise = initial
      original = exercise.problem_set.deep_dup
      addition = start_addition(exercise)
      context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)
      change.call(user)

      expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
        context: context, judged: judged, drafted_by: service).status).to eq(:superseded)
      expect(exercise.reload.problem_set).to eq(original)
    end
  end
  it "does not append after the separately bound judge credential rotates" do
    user.update!(api_keys: user.api_keys.merge("anthropic" => "sk-ant-planned-judge"))
    exercise = initial
    original = exercise.problem_set.deep_dup
    addition = start_addition(exercise)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)
      .with(generation_credentials: [ user.provider_credential_identity("anthropic") ])
    active = user.provider
    user.store_api_key("sk-ant-new-judge", provider: "anthropic")
    user.use_provider(active)
    user.save!

    expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
      context: context, judged: judged, drafted_by: service).status).to eq(:superseded)
    expect(exercise.reload.problem_set).to eq(original)
  end

  {
    "submission" => ->(user, exercise) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, submitted_at: Time.current) },
    "changed settings" => ->(user, _exercise) { user.update!(skill_level: user.skill_level == "senior" ? "junior" : "senior") },
    "newer set" => ->(user, exercise) { user.daily_exercises.create!(date: exercise.date + 1, generated_at: Time.current, problem_set: { "pattern" => { "question" => "New" } }) },
    "changed scope" => ->(_user, exercise) { exercise.update!(generated_at: exercise.generated_at + 1.minute) }
  }.each do |reason, change|
    it "does not append after #{reason}" do
      exercise = initial
      addition = start_addition(exercise)
      context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)
      change.call(user, exercise)
      before = exercise.reload.problem_set.deep_dup

      expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
        context: context, judged: judged, drafted_by: service).status).to eq(:superseded)
      expect(exercise.reload.problem_set).to eq(before)
    end
  end

  it "appends to a historical note-free set without losing its hidden keys or layout" do
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
      problem_set: { "pattern" => { "question" => "Old prompt", "answer_key" => "Private key" } })
    addition = start_addition(exercise)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)

    expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
      context: context, judged: judged, drafted_by: service).status).to eq(:saved)
    expect(exercise.reload.active_section_keys).to eq([ "pattern", addition.kind ])
    expect(exercise.problem_set.dig("pattern", "answer_key")).to eq("Private key")
  end

  it "preserves existing unknown plan metadata without extending the retired additions ledger" do
    original = { "pattern" => { "sequence" => 1, "assignment" => nil } }
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
      problem_set: { "pattern" => { "question" => "Old prompt" } },
      plan_notes: { "additions" => original, "future_metadata" => { "keep" => true } })
    addition = start_addition(exercise)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)

    expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
      context: context, judged: judged, drafted_by: service).status).to eq(:saved)
    expect(exercise.reload.plan_notes.fetch("additions")).to eq(original)
    expect(exercise.plan_notes.fetch("future_metadata")).to eq("keep" => true)
  end

  [ nil, 1, 2 ].each do |version|
    it "preserves a two-section historical envelope with note version #{version.inspect}" do
      schedule = format_one_note
      if version == 2
        schedule = schedule.except("phase", "omitted_kind").merge("version" => 2,
          "continuation" => { "kind_service" => {}, "service" => {} })
      end
      notes = { "daily_kinds" => DailyKinds::DEFAULT.map(&:key) }
      notes["practice_schedule"] = schedule if version
      exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, plan_notes: notes,
        problem_set: DailyKinds::DEFAULT.to_h { |kind| [ kind.key, { "question" => "Original #{kind.key}" } ] })
      original = exercise.problem_set.deep_dup
      addition = start_addition(exercise)
      context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
      judged = service.generate_judged_exercise(user, language: exercise.language, schedule_context: context)

      expect(PracticeGeneration.commit_append(user, addition: addition, claim: addition.claimed_at,
        context: context, judged: judged, drafted_by: service).status).to eq(:saved)
      expect(exercise.reload.problem_set.slice(*original.keys)).to eq(original)
      expect(exercise.active_section_keys).to eq(original.keys + [ addition.kind ])
      expect(exercise.practice_schedule.fetch("selected_kinds")).to eq(original.keys)
      expect(exercise.practice_schedule.fetch("assignments")).to eq(schedule.fetch("assignments")) if version
      expect(exercise.practice_schedule.fetch("sequence")).to eq(1)
    end
  end

  it "keeps an existing Bug Hunt trap excluded from an appended planning host" do
    trap = BugHuntGotchas.find("rb_memo_falsy")
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
      problem_set: { "code_review" => { "question" => "Find the issue", "concept" => trap.concept } },
      plan_notes: { "bug_hunt" => trap.id })
    addition = exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "pattern", draft_scope: exercise.draft_scope,
      date: exercise.date, status: "running", claimed_at: Time.current)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    plan = DailyPlan.for(user, language: exercise.language, schedule_context: context)

    expect(plan.code_review_gotcha).to eq(trap)
    expect(ConceptVocabulary.selectable_for_section("pattern", exercise.language, gotcha: plan.code_review_gotcha)).not_to include(trap.concept)
  end

  it "chooses a new Bug Hunt trap outside concepts already present in the set" do
    pin_code_review_mode(:bug_hunt)
    concept = BugHuntGotchas.for_language("ruby_rails").first.concept
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
      problem_set: { "pattern" => { "question" => "Explain", "concept" => concept } })
    addition = exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "code_review", draft_scope: exercise.draft_scope,
      date: exercise.date, status: "running", claimed_at: Time.current)
    context = PracticeGeneration.capture_addition(user, addition: addition, claim: addition.claimed_at)
    plan = DailyPlan.for(user, language: exercise.language, schedule_context: context)

    expect(plan.code_review_gotcha).to be_present
    expect(plan.code_review_gotcha.concept).not_to eq(concept)
  end
end
