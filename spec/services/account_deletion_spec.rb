require "rails_helper"

RSpec.describe AccountDeletion, type: :model do
  include ActiveJob::TestHelper

  def section(tag) = { "title" => tag, "piece_a" => "a", "piece_b" => "b", "answer_key" => { "better" => "a" } }

  def give_rows(user, tag)
    exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current.change(usec: 0), language: "ruby_rails",
                                     problem_set: { "design_comparison" => section(tag) })
    response = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
                                     ai_review: { "design_comparison" => { "rating" => "solid" } })
    response.review_follow_ups.create!(section: "design_comparison", role: :user, content: "Why #{tag}?")
    ExerciseAddition.create!(daily_exercise: exercise, request_uuid: SecureRandom.uuid, kind: "pattern",
                             draft_scope: exercise.draft_scope, date: exercise.date)
    DuckThread.create!(user: user, daily_exercise: exercise, draft_scope: exercise.draft_scope, threads: {})
    JudgeSolve.create!(user_id: user.id, daily_exercise: exercise, set_generated_at: exercise.generated_at, source: "live",
                       section: "design_comparison", attempt: 0, edit_check: false, shipped: true, edit_reverted: false,
                       rung: "senior", locked: false, key_better: "a", judge_pick: "a", matched: true,
                       judged_section: section(tag), judge_provider: "anthropic", judge_model: "claude-test")
    user.push_subscriptions.create!(endpoint: "https://fcm.googleapis.com/#{tag}", p256dh_key: "p", auth_key: "a")
    user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "anthropic", tokens_in: 1, tokens_out: 1)
    user.concept_masteries.create!(concept: "open_closed", language: "ruby_rails")
    user.featured_concepts.create!(week_of: Date.current.beginning_of_week, bucket: "ruby_rails", concept: "open_closed")
    user.level_suggestion_events.create!(kind: "code_review", action: "dismissed")
    user.daily_kind_swap_events.create!(place: 0, from_kind: "code_review", to_kind: "pattern", today_section: "no_set")
    SuggestedConcept.create!(language: "ruby_rails", normalized_name: "#{tag} idea", display_name: "#{tag} idea",
                             first_seen_at: Time.current, last_seen_at: Time.current, status: "dismissed",
                             reviewed_by: user, reviewed_at: Time.current)
    exercise
  end

  def stored_job(job)
    SolidQueue::Job.create!(queue_name: job.queue_name, class_name: job.class.name, arguments: job.serialize,
                            active_job_id: job.job_id, priority: 0)
  end

  def running(solid_job)
    process = SolidQueue::Process.create!(kind: "Worker", last_heartbeat_at: Time.current, pid: 1, hostname: "spec", name: "worker-spec")
    solid_job.ready_execution&.destroy!
    SolidQueue::ClaimedExecution.create!(job: solid_job, process_id: process.id)
    solid_job
  end

  def rows_in_every_table(held)
    held.transform_values(&:size)
  end

  let(:leaving) { create_user_with_key(email: "leaving@example.com") }
  let(:staying) { create_user_with_key(email: "staying@example.com") }

  it "deletes the account and every row naming it, and leaves another account's rows alone" do
    exercise = give_rows(leaving, "leaving")
    give_rows(staying, "staying")
    references = user_references
    held_before = user_ids_held(leaving, references)
    staying_before = rows_in_every_table(user_ids_held(staying, references))

    outcome = described_class.call(leaving)

    expect(outcome.status).to eq(:deleted)
    remaining = references.select do |ref|
      ref.target == :email ? rows_naming(ref, [ leaving.email ]).exists? : rows_naming(ref, held_before.fetch(ref.target, [])).exists?
    end
    expect(remaining.map { |ref| [ ref.table, ref.column ] }).to eq([])
    expect(held_before.keys).to include("daily_responses", "exercise_additions", "review_follow_ups", "judge_solves", "api_usages", "suggested_concepts")
    expect(rows_in_every_table(user_ids_held(staying, references))).to eq(staying_before)
    expect(SuggestedConcept.where(normalized_name: "leaving idea").pick(:reviewed_by_id, :status)).to eq([ nil, "dismissed" ])
    expect(DailyExercise.exists?(exercise.id)).to be(false)
  end

  it "cascades only the deleted account's catalogs even with the prior deletion map" do
    ref = UserReferences::Reference.new(table: "provider_model_catalogs", column: "user_id", target: "users")
    [ leaving, staying ].each do |owner|
      rows_naming(ref, [ owner.id ]).create!(provider: "openai", credential_revision: SecureRandom.uuid)
    end
    stub_const("AccountData::FATES", AccountData::FATES.except(ref.table))

    expect(described_class.call(leaving).status).to eq(:deleted)
    expect(rows_naming(ref, [ leaving.id, staying.id ]).pluck(:user_id)).to eq([ staying.id ])
  end

  {
    "section_rating_revisions" => { rating: "right_level" },
    "review_objections" => { missed_index: 0, graded_rating: "solid", graded_claim: "The read is repeated.", body: "The scope preloads both reads." }
  }.each do |table, attributes|
    it "cascades only the deleted account's #{table} even with the prior deletion map" do
      ref = UserReferences::Reference.new(table: table, column: "daily_response_id", target: "daily_responses")
      leaving_response = give_rows(leaving, "leaving").daily_response
      staying_response = give_rows(staying, "staying").daily_response
      [ leaving_response, staying_response ].each do |response|
        rows_naming(ref, [ response.id ]).create!(**attributes, section_key: "design_comparison", created_at: Time.current)
      end
      stub_const("AccountData::FATES", AccountData::FATES.except(table))

      expect(described_class.call(leaving).status).to eq(:deleted)
      expect(rows_naming(ref, [ leaving_response.id, staying_response.id ]).pluck(:daily_response_id)).to eq([ staying_response.id ])
    end
  end

  it "rejects another account's duck thread before it can block deleting the set's owner" do
    exercise = DailyExercise.create!(user: leaving, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                     problem_set: { "design_comparison" => section("leaving") })
    kept_exercise = give_rows(staying, "staying")
    thread = DuckThread.new(user: staying, daily_exercise: exercise, draft_scope: exercise.draft_scope)
    thread.save

    expect(described_class.call(leaving).status).to eq(:deleted)
    expect(thread).not_to be_persisted
    expect(thread.errors[:user]).to include("must own the set")
    expect(User.exists?(leaving.id)).to be(false)
    expect(DailyExercise.exists?(exercise.id)).to be(false)
    expect(User.exists?(staying.id)).to be(true)
    expect(DuckThread.exists?(daily_exercise: kept_exercise)).to be(true)
  end

  def learn_text(user, concept: "open_closed")
    reference = ConceptReference.create!(user: user, concept: concept, language: "ruby_rails", tagline: "t", explanation: "e",
                                         code_example: "c", senior_lens: "s", generation_version: 1)
    guide = RecognitionGuide.create!(user: user, group_key: "data_modeling", questions: "q", contrast: "c", misfires: "m")
    [ reference, guide ]
  end

  it "deletes the account's own Learn text and leaves another account's" do
    owned = learn_text(leaving)
    kept = learn_text(staying)

    described_class.call(leaving)

    expect(owned.map { |row| row.class.exists?(row.id) }).to eq([ false, false ])
    expect(kept.map { |row| row.class.exists?(row.id) }).to eq([ true, true ])
  end

  def learner_rows(user, tag)
    exercise = give_rows(user, tag)
    note = LearnerNote.create!(user: user, daily_exercise: exercise, body: "stuck on #{tag}", explanation: "in my words")
    item = LearnerItem.create!(user: user, concept: "open_closed", bucket: "ruby_rails", kind: "concept", label: "A label.",
                               evidence: [ { "date" => exercise.date.iso8601, "source" => "note" } ], expires_on: exercise.date + 14)
    [ note, item ]
  end

  it "deletes the account's learner notes and items and leaves another account's" do
    owned = learner_rows(leaving, "leaving")
    kept = learner_rows(staying, "staying")

    described_class.call(leaving)

    expect(LearnerNote.where(user_id: leaving.id).or(LearnerNote.where(id: owned.first.id))).to be_empty
    expect(LearnerItem.where(user_id: leaving.id)).to be_empty
    expect(kept.map { |row| row.class.exists?(row.id) }).to eq([ true, true ])
  end

  it "deletes the account's unfinished jobs and leaves a running one and another account's jobs" do
    give_rows(leaving, "leaving")
    response = leaving.daily_responses.first
    queued = stored_job(GenerateDailyExercisesJob.new(user_id: leaving.id))
    mailed = stored_job(ActionMailer::MailDeliveryJob.new("ReviewMailer", "send_review", "deliver_now", args: [ response ]))
    login_mail = stored_job(ActionMailer::MailDeliveryJob.new("UserMailer", "login_code", "deliver_now", args: [ leaving ]))
    running_job = running(stored_job(RegenerateExerciseJob.new(user_id: leaving.id)))
    other = stored_job(GenerateDailyExercisesJob.new(user_id: staying.id))
    shared = stored_job(SweepDuckThreadsJob.new)

    described_class.call(leaving)

    expect(SolidQueue::Job.where(id: [ queued.id, mailed.id, login_mail.id ])).to be_empty
    expect(SolidQueue::ReadyExecution.where(job_id: [ queued.id, mailed.id, login_mail.id ])).to be_empty
    expect(SolidQueue::Job.where(id: [ running_job.id, other.id, shared.id ]).count).to eq(3)
  end

  it "takes the user row, then the exercises, then the responses, then the mastery rows" do
    give_rows(leaving, "leaving")
    locked = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      table = payload[:sql][/FROM "(\w+)".*FOR UPDATE/m, 1]
      locked << table if table && locked.last != table
    end

    described_class.call(leaving)

    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(locked.first(4)).to eq(%w[users daily_exercises daily_responses concept_masteries])
  end

  it "refuses a fate kind it does not know and deletes nothing" do
    stub_const("AccountData::FATES", { "planted" => AccountData::Fate.of(:shred, "A fate kind no branch handles.") }
      .merge(AccountData::FATES))

    expect { described_class.call(leaving) }.to raise_error(ArgumentError, /shred/)
    expect(User.exists?(leaving.id)).to be(true)
  end

  it "reports an account that is already gone" do
    described_class.call(leaving)

    expect(described_class.call(leaving).status).to eq(:already_deleted)
  end
end
