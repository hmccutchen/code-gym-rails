require "rails_helper"
require Rails.root.join("db/migrate/20261006150000_create_invite_codes").to_s
require Rails.root.join("db/migrate/20261006150100_add_trial_to_users").to_s
require Rails.root.join("db/migrate/20261207120000_delete_trial_accounts_and_house_key_usage").to_s

RSpec.describe DeleteTrialAccountsAndHouseKeyUsage do
  include AuthHelpers
  include UserReferences

  let(:connection) { ActiveRecord::Base.connection }

  before do
    ActiveRecord::Migration.suppress_messages do
      CreateInviteCodes.new.migrate(:up)
      AddTrialToUsers.new.migrate(:up)
    end
    connection.add_column :api_usages, :house_key, :boolean, default: false, null: false
  end

  after { [ User, ApiUsage ].each(&:reset_column_information) }

  def migrate(direction = :up)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  def migration_statements
    statements = []
    record = ->(*, payload) { statements << payload[:sql] }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") { migrate }
    statements
  end

  def trial_era_deletion_tables
    %w[
      api_usages concept_masteries concept_references daily_exercises daily_kind_swaps daily_recalls
      daily_responses duck_threads exercise_additions featured_concepts judge_solves learner_items learner_notes
      level_suggestion_events push_subscriptions recognition_guides review_follow_ups users
    ]
  end

  def invite_id
    @invite_id ||= connection.select_value(<<~SQL)
      INSERT INTO invite_codes (code_digest, seats, redeemed_count, expires_at, trial_days, created_at, updated_at)
      VALUES ('digest', 9, 1, NOW(), 7, NOW(), NOW()) RETURNING id
    SQL
  end

  def update_row(table, id, columns)
    assignments = columns.map { |column, value| "#{column} = #{connection.quote(value)}" }.join(", ")
    connection.update("UPDATE #{table} SET #{assignments} WHERE id = #{id}")
  end

  def usage(user, house_key:)
    user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "anthropic", tokens_in: 1, tokens_out: 1)
        .tap { |row| update_row("api_usages", row.id, house_key: house_key) }
  end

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
    user.concept_masteries.create!(concept: "open_closed", language: "ruby_rails")
    user.featured_concepts.create!(week_of: Date.current.beginning_of_week, bucket: "ruby_rails", concept: "open_closed")
    user.level_suggestion_events.create!(kind: "code_review", action: "dismissed")
    user.daily_kind_swap_events.create!(place: 0, from_kind: "code_review", to_kind: "pattern", today_section: "no_set")
    ConceptReference.create!(user: user, concept: "open_closed", language: "ruby_rails", tagline: "t", explanation: "e",
                             code_example: "c", senior_lens: "s", generation_version: 1)
    RecognitionGuide.create!(user: user, group_key: "data_modeling", questions: "q", contrast: "c", misfires: "m")
    LearnerNote.create!(user: user, daily_exercise: exercise, body: "stuck on #{tag}", explanation: "in my words")
    LearnerItem.create!(user: user, concept: "open_closed", bucket: "ruby_rails", kind: "concept", label: "A label.",
                        evidence: [ { "date" => exercise.date.iso8601, "source" => "note" } ], expires_on: exercise.date + 14)
    DailyRecall.create!(user: user, daily_exercise: exercise, date: exercise.date, question_id: "example", question_version: 1,
                        status: "offered", draft_scope: exercise.draft_scope, manifest_revision: 1,
                        selected_at: Time.current, exposed_at: Time.current)
    SuggestedConcept.create!(language: "ruby_rails", normalized_name: "#{tag} idea", display_name: "#{tag} idea",
                             first_seen_at: Time.current, last_seen_at: Time.current, status: "dismissed",
                             reviewed_by: user, reviewed_at: Time.current)
    user
  end

  def trial(user, **columns)
    update_row("users", user.id, { trial_started_at: 9.days.ago, trial_ends_at: 2.days.ago, trial_consented_at: 9.days.ago }.merge(columns))
    user
  end

  def expected_outcomes
    { never_converted: :deleted, invite_only: :deleted, anonymized_trial: :deleted,
      converted_with_key: :kept, converted_then_wiped: :kept, converted_then_removed_key: :kept, never_on_trial: :kept,
      trial_holding_key: :kept, trial_holding_key_with_house_usage: :kept }
  end

  def converted(email, provider_after:)
    user = trial(create_user_with_key(email: email))
    usage(user, house_key: false)
    update_row("users", user.id, api_keys: nil, provider: provider_after) unless provider_after == :kept
    user
  end

  def build(name)
    case name
    when :never_converted then trial(User.create!(email: "never@example.com")).tap { |user| usage(user, house_key: true) }
    when :invite_only then User.create!(email: "invite@example.com").tap { |user| update_row("users", user.id, invite_code_id: invite_id) }
    when :anonymized_trial then trial(User.create!(email: "anon@example.com"), anonymized_at: Time.current)
    when :converted_with_key then converted("key@example.com", provider_after: :kept)
    when :converted_then_wiped then converted("wiped@example.com", provider_after: "anthropic")
    when :converted_then_removed_key then converted("removed@example.com", provider_after: nil)
    when :never_on_trial then User.create!(email: "plain@example.com")
    when :trial_holding_key then trial(create_user_with_key(email: "holding@example.com"))
    when :trial_holding_key_with_house_usage
      trial(create_user_with_key(email: "holding-house@example.com")).tap { |user| usage(user, house_key: true) }
    end
  end

  it "deletes only the trial accounts with no key and no own-key usage" do
    users = expected_outcomes.keys.index_with { |name| build(name) }

    migrate

    outcomes = users.transform_values { |user| User.exists?(user.id) ? :kept : :deleted }
    expect(outcomes).to eq(expected_outcomes)
  end

  it "deletes every row naming a deleted trial account and leaves a kept account's rows as they were" do
    gone = give_rows(build(:never_converted), "gone")
    kept = [ give_rows(build(:converted_then_wiped), "kept"), give_rows(build(:trial_holding_key), "holding") ]
    references = user_references
    held = user_ids_held(gone, references)
    kept_before = kept.map { |user| user_ids_held(user, references).transform_values(&:size) }
    expect(trial_era_deletion_tables.reject { |table| held.fetch(table, []).any? }).to eq([])
    expect(trial_era_deletion_tables.reject { |table| user_ids_held(kept.first, references).fetch(table, []).any? }).to eq([])

    migrate

    left = references.select { |ref| ref.target != :email && rows_naming(ref, held.fetch(ref.target, [])).exists? }
    expect(left.map { |ref| [ ref.table, ref.column ] }).to eq([])
    expect(SuggestedConcept.find_by(normalized_name: "gone idea").reviewed_by_id).to be_nil
    expect(kept.map { |user| user_ids_held(user, references).transform_values(&:size) }).to eq(kept_before)
  end

  it "deletes from exactly the tables the account fate map covered when trial accounts were removed" do
    deleted_from = migration_statements.filter_map { |sql| sql[/\ADELETE FROM (\w+)/, 1] }.uniq

    expect(deleted_from).to match_array(trial_era_deletion_tables)
  end

  it "reads the trial accounts in one statement that locks each account it records" do
    statements = migration_statements
    creating = statements.grep(/CREATE TEMPORARY TABLE trial_account_ids/)

    expect(creating.size).to eq(1)
    expect(creating.first).to include("FOR UPDATE")
    expect(statements.count { |sql| sql.include?(described_class::TRIAL_ACCOUNT) }).to eq(1)
  end

  it "deletes every house-key usage row, a kept account's included, and keeps own-key rows" do
    user = build(:converted_with_key)
    own = ApiUsage.where(user: user).sole
    usage(user, house_key: true)

    migrate

    expect(ApiUsage.where(user: user).pluck(:id)).to eq([ own.id ])
    expect(connection.select_value("SELECT COUNT(*) FROM api_usages WHERE house_key")).to eq(0)
  end

  it "changes no schema, so the release still running keeps working" do
    migrate

    expect(connection.table_exists?(:invite_codes)).to be(true)
    expect(connection.column_exists?(:users, :trial_ends_at)).to be(true)
    expect(connection.column_exists?(:api_usages, :house_key)).to be(true)
    expect(connection.table_exists?(:trial_account_ids)).to be(false)
  end

  it "refuses to roll back, since the deleted accounts cannot come back" do
    migrate

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
  end
end
