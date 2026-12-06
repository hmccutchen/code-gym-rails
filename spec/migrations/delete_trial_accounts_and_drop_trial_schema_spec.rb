require "rails_helper"
require Rails.root.join("db/migrate/20261006150000_create_invite_codes").to_s
require Rails.root.join("db/migrate/20261006150100_add_trial_to_users").to_s
require Rails.root.join("db/migrate/20261207120000_delete_trial_accounts_and_drop_trial_schema").to_s

RSpec.describe DeleteTrialAccountsAndDropTrialSchema do
  include AuthHelpers
  include UserReferences

  let(:connection) { ActiveRecord::Base.connection }

  before do
    ActiveRecord::Migration.suppress_messages do
      CreateInviteCodes.new.migrate(:up)
      AddTrialToUsers.new.migrate(:up)
    end
    connection.add_column :api_usages, :house_key, :boolean, default: false, null: false
    connection.add_index :api_usages, %i[provider house_key created_at]
    reset_models
  end

  after { reset_models }

  def reset_models = [ User, ApiUsage ].each(&:reset_column_information)

  def migrate_up
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }
    reset_models
  end

  def invite_id
    @invite_id ||= connection.select_value(<<~SQL)
      INSERT INTO invite_codes (code_digest, seats, redeemed_count, expires_at, trial_days, created_at, updated_at)
      VALUES ('digest', 2, 1, NOW(), 7, NOW(), NOW()) RETURNING id
    SQL
  end

  def mark_trial(user, columns)
    assignments = columns.map { |column, value| "#{column} = #{connection.quote(value)}" }.join(", ")
    connection.update("UPDATE users SET #{assignments} WHERE id = #{user.id}")
    user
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
    user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "anthropic", tokens_in: 1, tokens_out: 1)
    user.concept_masteries.create!(concept: "open_closed", language: "ruby_rails")
    user.featured_concepts.create!(week_of: Date.current.beginning_of_week, bucket: "ruby_rails", concept: "open_closed")
    user.level_suggestion_events.create!(kind: "code_review", action: "dismissed")
    user.daily_kind_swap_events.create!(place: 0, from_kind: "code_review", to_kind: "pattern", today_section: "no_set")
    ConceptReference.create!(user: user, concept: "open_closed", language: "ruby_rails", tagline: "t", explanation: "e",
                             code_example: "c", senior_lens: "s", generation_version: 1)
    RecognitionGuide.create!(user: user, group_key: "data_modeling", questions: "q", contrast: "c", misfires: "m")
    SuggestedConcept.create!(language: "ruby_rails", normalized_name: "#{tag} idea", display_name: "#{tag} idea",
                             first_seen_at: Time.current, last_seen_at: Time.current, status: "dismissed",
                             reviewed_by: user, reviewed_at: Time.current)
    user
  end

  def row_counts(user, references) = user_ids_held(user, references).transform_values(&:size)

  it "deletes each trial account with no key of its own and every row naming it" do
    invited = mark_trial(give_rows(User.create!(email: "invited@example.com"), "invited"), invite_code_id: invite_id)
    ended = mark_trial(give_rows(User.create!(email: "ended@example.com"), "ended"),
                       trial_started_at: 9.days.ago, trial_ends_at: 2.days.ago, trial_consented_at: 9.days.ago)
    references = user_references
    held = [ invited, ended ].map { |user| user_ids_held(user, references) }

    migrate_up

    expect(User.where(id: [ invited.id, ended.id ])).to be_empty
    left = references.select do |ref|
      ids = held.flat_map { |rows| rows.fetch(ref.target, []) }
      ref.target != :email && rows_naming(ref, ids).exists?
    end
    expect(left.map { |ref| [ ref.table, ref.column ] }).to eq([])
    expect(held.first.keys).to include("review_follow_ups", "exercise_additions", "judge_solves", "suggested_concepts", "recognition_guides")
    expect(SuggestedConcept.where(normalized_name: %w[invited\ idea ended\ idea]).pluck(:reviewed_by_id)).to eq([ nil, nil ])
  end

  it "keeps an account that saved its own key after a trial, and an account that never had one, with all their rows" do
    converted = mark_trial(give_rows(create_user_with_key(email: "converted@example.com"), "converted"),
                           invite_code_id: invite_id, trial_ends_at: 2.days.ago)
    plain = give_rows(create_user_with_key(email: "plain@example.com"), "plain")
    references = user_references
    before_counts = [ converted, plain ].map { |user| row_counts(user, references) }

    migrate_up

    expect([ converted, plain ].map { |user| row_counts(user, references) }).to eq(before_counts)
    expect(converted.reload.api_key).to be_present
  end

  it "deletes every house-key usage row and keeps own-key rows" do
    user = create_user_with_key(email: "own@example.com")
    own = user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "anthropic", tokens_in: 1, tokens_out: 1)
    house = user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "gemini", tokens_in: 1, tokens_out: 1)
    house.update_columns(house_key: true)

    migrate_up

    expect(ApiUsage.where(user: user).pluck(:id)).to eq([ own.id ])
  end

  it "drops the trial columns, the invite codes table and the house-key column with their index and foreign key" do
    migrate_up

    expect(connection.table_exists?(:invite_codes)).to be(false)
    expect(connection.foreign_keys(:users).map(&:to_table)).not_to include("invite_codes")
    expect(connection.columns(:users).map(&:name)).not_to include("invite_code_id", "trial_started_at", "trial_ends_at", "trial_consented_at")
    expect(connection.column_exists?(:api_usages, :house_key)).to be(false)
    expect(connection.index_name_exists?(:api_usages, "index_api_usages_on_provider_and_house_key_and_created_at")).to be(false)
  end

  it "refuses to roll back, since the deleted accounts cannot come back" do
    migrate_up

    expect { ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:down) } }
      .to raise_error(ActiveRecord::IrreversibleMigration)
  end
end
