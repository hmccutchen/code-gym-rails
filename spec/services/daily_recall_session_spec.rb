require "rails_helper"

RSpec.describe "Daily recall sessions", type: :model do
  let(:user) { create_fake_provider_user }
  let!(:exercise) { set_for(Date.current, "architecture", "tradeoffs") }
  let(:question) do
    double("question", id: "ruby-example", version: 1, concept: "open_closed", bucket: "ruby_rails",
      explanation: "Add behavior without rewriting the existing behavior.",
      public_payload: { id: "ruby-example", version: 1, stem: "Which change preserves existing behavior?",
        choices: [ { "id" => "a", "text" => "Extend it" }, { "id" => "b", "text" => "Replace everything" }, { "id" => "c", "text" => "Remove it" } ] })
  end

  around { |example| Time.use_zone(User::DEFAULT_TIME_ZONE) { travel_to(Time.zone.local(2026, 11, 30, 12)) { example.run } } }

  before do
    allow(RecallQuestionBank).to receive(:all).and_return([ question ])
    allow(RecallQuestionBank).to receive(:find).with(question.id, question.version).and_return(question)
    allow(RecallSafety).to receive(:safe?).and_return(true)
    allow(question).to receive(:choice?) { |choice| %w[a b c].include?(choice) }
    allow(question).to receive(:correct?) { |choice| choice == "a" }
  end

  def set_for(date, key = "code_review", concept = "open_closed")
    user.daily_exercises.create!(date: date, language: "ruby_rails", generated_at: Time.current,
      section_order: [ key ], problem_set: { key => { "question" => "Explain the choice.", "concept" => concept } })
  end

  def encounter(answer: "Use an extension point.", submitted: true, tags: { "code_review" => "open_closed" })
    old = set_for(Date.yesterday)
    old.create_daily_response!(user: user, date: old.date, answers: { "code_review" => answer },
      concept_tags: tags, submitted_at: submitted ? 1.day.ago : nil)
  end

  def offer(scope: exercise.draft_scope)
    DailyRecallSession.offer(user: user, draft_scope: scope)
  end

  def complete(row, status: "answered", choice_id: "a", date: row.date.iso8601)
    DailyRecallSession.complete(user: user, id: row.id, date: date, status: status, choice_id: choice_id)
  end

  it "offers only previously answered submitted material without exposing the answer" do
    encounter
    result = offer
    expect(result.status).to eq(:offered)
    expect(result.payload.fetch(:recall).fetch(:question)).to eq(question.public_payload)
    expect(result.payload.to_json).not_to include("explanation", "correct_choice", "open_closed")
    row = user.daily_recalls.sole
    expect(row).to have_attributes(status: "offered", date: Date.current, question_id: question.id, question_version: 1)
    expect(row.exposed_at).to be_present
    expect { offer }.not_to change(DailyRecall, :count)
  end

  [ :unseen, :unsubmitted, :skipped, :malformed ].each do |history|
    it "omits #{history} history" do
      case history
      when :unsubmitted then encounter(submitted: false)
      when :skipped then encounter(answer: "")
      when :malformed then encounter(tags: [ "open_closed" ])
      end
      expect(offer.status).to eq(:omitted)
      expect(user.daily_recalls).to be_empty
    end
  end

  [ :empty_bank, :unsafe_bank ].each do |bank|
    it "omits #{bank} without reading encounter or recall history", :aggregate_failures do
      encounter
      allow(RecallQuestionBank).to receive(:all).and_return([]) if bank == :empty_bank
      allow(RecallSafety).to receive(:safe?).and_return(false) if bank == :unsafe_bank
      session = DailyRecallSession.new(user.id)
      allow(session).to receive(:encounters).and_call_original
      allow(session).to receive(:history).and_call_original

      expect(session.offer(exercise.draft_scope).status).to eq(:omitted)
      expect(session).not_to have_received(:encounters)
      expect(session).not_to have_received(:history)
      expect(user.daily_recalls).to be_empty
    end
  end

  it "records correct and uncertain outcomes separately and never replaces a completed offer" do
    encounter
    offer
    row = user.daily_recalls.sole
    result = complete(row)
    expect(result.payload).to include(status: "answered", result: "correct", explanation: question.explanation)
    expect(row.reload.completed_at).to be_present
    expect(complete(row, status: "uncertain").payload).to include(status: "answered", result: "correct")
    expect(offer.status).to eq(:completed)
    expect(user.daily_recalls.count).to eq(1)
  end

  it "does not return feedback to a skip racing an already recorded answer" do
    encounter
    offer
    row = user.daily_recalls.sole
    complete(row)
    expect(complete(row, status: "skipped", choice_id: nil).payload).to eq(status: "answered", result: "correct")
  end

  it "validates choices before completing and stores uncertainty without a grade" do
    encounter
    offer
    row = user.daily_recalls.sole
    expect(complete(row, choice_id: "forged").status).to eq(:invalid)
    expect(row.reload.status).to eq("offered")
    expect(complete(row, status: "uncertain", choice_id: nil).payload).to include(status: "uncertain", result: nil, explanation: question.explanation)
  end

  it "skips an offered question once practice has a draft" do
    encounter
    offer
    exercise.create_daily_response!(user: user, date: exercise.date, answers: { "architecture" => "Consider demand." })
    expect(offer.status).to eq(:completed)
    expect(user.daily_recalls.sole).to have_attributes(status: "skipped", result: nil)
  end

  it "omits a new offer after practice begins" do
    encounter
    exercise.create_daily_response!(user: user, date: exercise.date, section_ratings: { "architecture" => "too_hard" })
    expect(offer.status).to eq(:omitted)
    expect(user.daily_recalls).to be_empty
  end

  it "invalidates an unsafe changed exercise without replacing the exposed question" do
    encounter
    offer
    row = user.daily_recalls.sole
    allow(RecallSafety).to receive(:safe?).and_return(false)
    expect(complete(row).payload).to eq(status: "invalidated", result: nil)
    expect(row.reload.status).to eq("invalidated")
    allow(RecallSafety).to receive(:safe?).and_return(true)
    expect(offer.status).to eq(:completed)
  end

  it "preserves a completed result but withholds feedback after the set changes" do
    encounter
    offer
    row = user.daily_recalls.sole
    complete(row)
    allow(RecallSafety).to receive(:safe?).and_return(false)
    expect(complete(row).payload).to eq(status: "answered", result: "correct")
    expect(row.reload.status).to eq("answered")
  end

  it "invalidates an existing offer when its language bucket is no longer accessible" do
    encounter
    offer
    user.update!(language: "javascript")
    expect(offer.status).to eq(:completed)
    expect(user.daily_recalls.sole.status).to eq("invalidated")
  end

  it "rechecks language access before recording an answer" do
    encounter
    offer
    row = user.daily_recalls.sole
    user.update!(language: "javascript")
    expect(complete(row).payload).to eq(status: "invalidated", result: nil)
    expect(row.reload.selected_choice).to be_nil
  end

  it "preserves completed results but withholds feedback after a language change" do
    encounter
    offer
    row = user.daily_recalls.sole
    complete(row)
    user.update!(language: "javascript")
    expect(complete(row).payload).to eq(status: "answered", result: "correct")
  end

  it "rejects yesterday's card without creating today's interaction" do
    encounter
    offer
    row = user.daily_recalls.sole
    travel 1.day
    expect(complete(row).status).to eq(:stale)
    expect(row.reload.status).to eq("offered")
    expect(user.daily_recalls.count).to eq(1)
  end

  it "rejects another account's row" do
    encounter
    offer
    row = user.daily_recalls.sole
    other = create_fake_provider_user(email: "other@example.com")
    result = DailyRecallSession.complete(user: other, id: row.id, date: row.date.iso8601, status: "skipped")
    expect(result.status).to eq(:not_found)
    expect(row.reload.status).to eq("offered")
  end

  it "does not make an earlier dated set submitted today eligible" do
    old = encounter
    old.update!(submitted_at: Time.current)
    expect(offer.status).to eq(:omitted)
  end

  it "uses the account's current zone while keeping prior row dates fixed" do
    encounter
    travel_to(Time.utc(2026, 12, 1, 1))
      user.update!(time_zone: "America/New_York")
      result = offer
      expect(result.status).to eq(:offered)
      row = user.daily_recalls.sole
      expect(row.date).to eq(Date.new(2026, 11, 30))
      user.update!(time_zone: "UTC")
      expect(complete(row).status).to eq(:stale)
      user.update!(time_zone: "America/New_York")
      expect(offer.payload.fetch(:recall).fetch(:id)).to eq(row.id)
  end

  it "keeps recall outcomes out of exercise and assessment state" do
    prior = encounter
    before = [ user.attributes, exercise.attributes, prior.attributes ]
    expect(AiService).not_to receive(:for)
    offer
    complete(user.daily_recalls.sole, choice_id: "b")
    expect([ user.reload.attributes, exercise.reload.attributes, prior.reload.attributes ]).to eq(before)
    expect(user.concept_masteries).to be_empty
    expect(user.api_usages).to be_empty
  end

  [ [ "answered", "a" ], [ "answered", "b" ], [ "uncertain", nil ], [ "skipped", nil ] ].each do |status, choice|
    it "keeps the same plan after recall #{status} with choice #{choice.inspect}" do
      encounter
      plan = lambda do
        random = Random.new(42)
        allow(WeightedRoll).to receive(:rand) { random.rand }
        DailyPlan.for(user.reload, language: user.language)
      end
      before = plan.call

      offer
      complete(user.daily_recalls.sole, status: status, choice_id: choice)

      expect(plan.call).to eq(before)
    end
  end

  it "requires the current set scope for offers without carrying a held set" do
    encounter
    expect(offer(scope: "wrong").status).to eq(:stale)
    exercise.update!(date: 2.days.ago.to_date)
    user.update!(paused_generation_at: 3.days.ago)
    before = exercise.attributes
    expect(offer.status).to eq(:offered)
    expect(exercise.reload.attributes).to eq(before)
  end

  it "deletes recall records with their owner" do
    encounter
    offer
    expect { AccountDeletion.call(user) }.to change(DailyRecall, :count).by(-1)
  end

  it "excludes unexposed questions before limiting static and generated history" do
    encounter
    pending, static, generated = [ Date.yesterday, Date.current - 2, Date.current - 3 ].map do |date|
      prior = user.daily_exercises.find_by(date: date) || set_for(date)
      { date: date, daily_exercise: prior, draft_scope: prior.draft_scope, manifest_revision: prior.manifest_revision,
        question_version: 1 }
    end
    user.daily_recalls.create!(**static, question_id: question.id, selected_at: 2.days.ago, exposed_at: 2.days.ago)
    question_id = SecureRandom.uuid
    payload = {
      "schema_version" => 1, "concept" => "open_closed", "bucket" => "ruby_rails", "purpose" => "retention",
      "stem" => "Which change keeps the public contract?", "explanation" => "An additive change preserves old callers.",
      "choices" => [ { "id" => "a", "text" => "Add an option" }, { "id" => "b", "text" => "Rename the method" },
        { "id" => "c", "text" => "Require another argument" } ], "correct_choice_id" => "a"
    }
    user.daily_recalls.create!(**generated, source: "dynamic", question_id: question_id, question_payload: payload,
      selected_at: 3.days.ago, exposed_at: 3.days.ago, completed_at: 3.days.ago, status: "uncertain")
    user.daily_recalls.create!(**pending, source: "dynamic", question_id: SecureRandom.uuid, status: "pending")
    stub_const("RecallHistory::LIMIT", 2)
    allow(RecallSelection).to receive(:pick).and_call_original

    expect(offer.status).to eq(:offered)
    expect(RecallSelection).to have_received(:pick).with(hash_including(history: [
      a_hash_including(question_id: question.id, concept: question.concept, bucket: question.bucket),
      a_hash_including(question_id: question_id, status: "uncertain", concept: "open_closed", bucket: "ruby_rails")
    ]))
  end

  context "with a generated question still being written" do
    def running(selected_at)
      user.daily_recalls.create!(daily_exercise: exercise, date: Date.current, source: "dynamic", question_id: SecureRandom.uuid,
        question_version: 1, draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision,
        status: "running", selected_at: selected_at)
    end

    it "sweeps a reservation older than the preparation job's budget so the offer goes on" do
      encounter
      running(DailyRecall::PREPARATION_STALE_AFTER.ago - 1.second)

      expect(offer.status).to eq(:offered)
      expect(user.daily_recalls.sole).to have_attributes(source: "static", status: "offered", question_id: question.id)
    end

    it "leaves a reservation within the budget to the job that holds it and omits the card" do
      encounter
      row = running(DailyRecall::PREPARATION_STALE_AFTER.ago + 1.minute)

      expect(offer.status).to eq(:omitted)
      expect(user.daily_recalls.sole).to eq(row)
      expect(row.reload.status).to eq("running")
    end
  end

  context "with real safety checks" do
    before do
      allow(RecallSafety).to receive(:safe?).and_call_original
      allow(question).to receive_messages(safe_contexts: [ { "kind" => "architecture", "concept" => "build_vs_buy" } ],
        conflict_concepts: [], conflict_terms: [])
      exercise.update!(problem_set: { "architecture" => { "concept" => "build_vs_buy",
        "question" => "Which option meets the team's constraints?", "scenario" => "A team needs an internal tool.",
        "options" => [ "Build", "Buy" ] } })
      encounter(tags: { "code_review" => question.concept })
    end

    %w[answer_key planted_ambiguities].each do |field|
      it "omits an offer when the current section carries unexpected #{field}" do
        exercise.update!(problem_set: { "architecture" => exercise.problem_set.fetch("architecture").merge(field => nil) })
        expect(offer.status).to eq(:omitted)
        expect(user.daily_recalls).to be_empty
      end

      it "withholds feedback when #{field} appears after exposure" do
        expect(offer.status).to eq(:offered)
        row = user.daily_recalls.sole
        exercise.update!(problem_set: { "architecture" => exercise.problem_set.fetch("architecture").merge(field => []) })
        expect(complete(row, status: "uncertain", choice_id: nil).payload).to eq(status: "invalidated", result: nil)
        expect(row.reload.status).to eq("invalidated")
      end
    end
  end
  context "with a generated reinforcement question ready for the offer" do
    include FindingSourceFixtures

    let(:practice) do
      response = finding_source_response(user, date: Date.yesterday)
      response.update!(submitted_at: Date.yesterday.in_time_zone.noon)
      source = FindingSource.for(response, "code_review")
      response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "scheduled", scheduled_at: Time.current)
    end

    def ready(purpose: "reinforcement")
      payload = { "schema_version" => 1, "concept" => "n_plus_one", "bucket" => "ruby_rails", "purpose" => purpose,
        "stem" => "What makes the query count grow with the list?", "explanation" => "Each unloaded association read runs a query.",
        "choices" => [ { "id" => "a", "text" => "One query per record" }, { "id" => "b", "text" => "Sorting in Ruby" },
          { "id" => "c", "text" => "A partial per row" } ], "correct_choice_id" => "a" }
      user.daily_recalls.create!(daily_exercise: exercise, date: Date.current, source: "dynamic", question_id: SecureRandom.uuid,
        question_version: 1, draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision,
        status: "ready", selected_at: Time.current, question_payload: payload)
    end

    it "offers it while a current objective still has its concept and bucket" do
      practice
      row = ready
      expect(offer.status).to eq(:offered)
      expect(row.reload.status).to eq("offered")
    end

    it "withdraws it at offer time once the learner's objection removed its objective" do
      contest_missed_claim(practice.source_response)
      row = ready
      expect(offer.status).to eq(:omitted)
      expect(row.reload).to have_attributes(status: "unavailable", exposed_at: nil)
    end

    it "withdraws it when only a retention objective for the same concept and bucket remains" do
      retention = RecallObjectives::Objective.new(concept: "n_plus_one", bucket: "ruby_rails", purpose: "retention",
        criterion: nil, criterion_version: nil, finding_key: nil)
      allow(RecallObjectives).to receive(:for).with(user).and_return([ retention ])
      row = ready
      expect(offer.status).to eq(:omitted)
      expect(row.reload.status).to eq("unavailable")
    end

    it "keeps a retention question, which no finding objection can remove" do
      row = ready(purpose: "retention")
      expect(offer.status).to eq(:offered)
      expect(row.reload.status).to eq("offered")
    end
  end
end
