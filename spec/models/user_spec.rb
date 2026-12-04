require "rails_helper"

RSpec.describe User, type: :model do
  def create_user(email: "dev@example.com")
    User.create!(email: email)
  end

  describe "validations" do
    it "requires a valid email" do
      user = User.new(email: "not-an-email")
      expect(user).not_to be_valid
      expect(user.errors[:email]).to be_present
    end

    it "rejects duplicate emails case-insensitively" do
      create_user(email: "dev@example.com")
      dupe = User.new(email: "DEV@example.com")
      expect(dupe).not_to be_valid
    end

    it "downcases email before saving" do
      user = User.create!(email: "MiXeD@Example.COM")
      expect(user.reload.email).to eq("mixed@example.com")
    end

    it "strips surrounding spaces from email before validating it" do
      user = User.create!(email: " A@B.com ")
      expect(user.reload.email).to eq("a@b.com")
    end

    it "finds a user by an email typed with spaces and capitals" do
      user = create_user(email: "dev@example.com")
      expect(User.find_by(email: " DEV@Example.com ")).to eq(user)
    end

    it "allows a nil provider" do
      user = User.new(email: "dev@example.com", provider: nil)
      expect(user).to be_valid
    end

    it "accepts anthropic, gemini or openai as the provider" do
      expect(User.new(email: "a@example.com", provider: "anthropic")).to be_valid
      expect(User.new(email: "b@example.com", provider: "gemini")).to be_valid
      expect(User.new(email: "d@example.com", provider: "openai")).to be_valid
    end

    it "rejects an unrecognized provider" do
      user = User.new(email: "c@example.com", provider: "mistral")
      expect(user).not_to be_valid
      expect(user.errors[:provider]).to be_present
    end

    it "defaults language to ruby_rails" do
      user = create_user
      expect(user.language).to eq("ruby_rails")
    end

    it "accepts ruby_rails, javascript, or mixed as the language" do
      expect(User.new(email: "d@example.com", language: "ruby_rails")).to be_valid
      expect(User.new(email: "e@example.com", language: "javascript")).to be_valid
      expect(User.new(email: "f@example.com", language: "mixed")).to be_valid
    end

    it "rejects an unrecognized language" do
      user = User.new(email: "g@example.com", language: "python")
      expect(user).not_to be_valid
      expect(user.errors[:language]).to be_present
    end
  end

  describe "api key encryption" do
    it "persists the api key across reloads" do
      user = create_user
      user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-secret123" })

      expect(user.reload.api_key).to eq("sk-ant-secret123")
      expect(user.api_key_present?).to be true
    end

    it "stores the key encrypted, not in plaintext" do
      user = create_user
      user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-secret123" })

      raw = ActiveRecord::Base.connection.select_value(
        "SELECT api_keys FROM users WHERE id = #{user.id}"
      )
      expect(raw).to be_present
      expect(raw).not_to include("sk-ant-secret123")
    end

    it "reports api_key_present? false when no key is set" do
      expect(create_user.api_key_present?).to be false
    end
  end

  describe ".signed_in" do
    it "resolves a session id to its account" do
      user = create_user

      expect(User.signed_in(user.id)).to eq(user)
    end

    it "resolves nothing for an anonymized account or an empty session" do
      user = create_user
      user.anonymize!

      expect(User.signed_in(user.id)).to be_nil
      expect(User.signed_in(nil)).to be_nil
    end
  end

  describe ".login_pending?" do
    it "stays pending until the later of the request and the code mailed for it expires" do
      user = create_user
      requested_at = Time.current
      travel(3.minutes) { user.generate_login_code! }

      travel(12.minutes) { expect(User.login_pending?(email: user.email, requested_at: requested_at)).to be(true) }
      travel(13.minutes + 1.second) { expect(User.login_pending?(email: user.email, requested_at: requested_at)).to be(false) }
    end

    it "runs from the request while no code has been minted, as when the mail job has not run yet" do
      user = create_user
      requested_at = Time.current

      travel(User::LOGIN_CODE_EXPIRY - 1.second) { expect(User.login_pending?(email: user.email, requested_at: requested_at)).to be(true) }
      travel(User::LOGIN_CODE_EXPIRY + 1.second) { expect(User.login_pending?(email: user.email, requested_at: requested_at)).to be(false) }
    end
  end

  describe ".authenticate_login_code with a block" do
    it "yields the account inside the row lock, so a waiting duplicate sees what the block wrote" do
      user = create_user
      code = user.generate_login_code!
      in_transaction = nil

      User.authenticate_login_code(email: user.email, code: code) { in_transaction = User.connection.transaction_open? }

      expect(in_transaction).to be(true)
    end

    it "doesn't yield for a wrong code" do
      user = create_user
      code = user.generate_login_code!

      expect { |block| User.authenticate_login_code(email: user.email, code: wrong_code_for(code), &block) }.not_to yield_control
    end
  end

  describe "login codes" do
    it "generates a code digest, with attempts reset to zero" do
      user = create_user
      user.generate_login_code!

      expect(user.reload.login_code_digest).to be_present
      expect(user.login_code_attempts).to eq(0)
    end

    it "returns a 6-digit raw code" do
      user = create_user
      raw_code = user.generate_login_code!

      expect(raw_code).to match(/\A\d{6}\z/)
    end

    it "stores only a digest, never the raw code" do
      user = create_user
      raw_code = user.generate_login_code!

      digest = user.reload.login_code_digest
      expect(digest).not_to eq(raw_code)
      expect(BCrypt::Password.new(digest)).to eq(raw_code)
    end

    it "authenticates with the correct code and invalidates it" do
      user = create_user
      raw_code = user.generate_login_code!

      expect(User.authenticate_login_code(email: user.email, code: raw_code)).to eq(user)
      expect(user.reload.login_code_digest).to be_nil
    end

    it "returns nil and increments attempts for a wrong code" do
      user = create_user
      raw_code = user.generate_login_code!

      expect(User.authenticate_login_code(email: user.email, code: wrong_code_for(raw_code))).to be_nil
      expect(user.reload.login_code_attempts).to eq(1)
      expect(user.login_code_digest).to be_present
    end

    it "locks out and invalidates the code after 5 wrong attempts" do
      user = create_user
      raw_code = user.generate_login_code!
      wrong = wrong_code_for(raw_code)

      4.times { User.authenticate_login_code(email: user.email, code: wrong) }
      expect(user.reload.login_code_digest).to be_present

      User.authenticate_login_code(email: user.email, code: wrong)
      expect(user.reload.login_code_digest).to be_nil
    end

    it "invalidates the code once it has already been used" do
      user = create_user
      raw_code = user.generate_login_code!

      user.clear_login_code!

      expect(User.authenticate_login_code(email: user.email, code: raw_code)).to be_nil
    end

    it "expires the code after LOGIN_CODE_EXPIRY" do
      user = create_user
      raw_code = user.generate_login_code!

      travel(User::LOGIN_CODE_EXPIRY + 1.minute) do
        expect(User.authenticate_login_code(email: user.email, code: raw_code)).to be_nil
      end
    end

    it "accepts a code at 9 minutes and refuses it at 11" do
      user = create_user
      raw_code = user.generate_login_code!
      travel(9.minutes) { expect(User.authenticate_login_code(email: user.email, code: raw_code)).to eq(user) }

      raw_code = user.generate_login_code!
      travel(11.minutes) { expect(User.authenticate_login_code(email: user.email, code: raw_code)).to be_nil }
    end

    it "returns nil for an email with no pending login" do
      create_user
      expect(User.authenticate_login_code(email: "nobody@example.com", code: "123456")).to be_nil
    end

    it "clears the code when the account is anonymized" do
      user = create_user
      user.generate_login_code!

      user.anonymize!

      expect(user.reload.login_code_digest).to be_nil
    end
  end

  describe "#recent_performance sections_answered" do
    it "counts a section answered on the same terms the dashboard and history do" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {} }, generated_at: Time.current)
      daily_response = DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        ai_review: { "code_review" => { "rating" => "solid" } },
        answers: { "code_review" => "Found the N+1 in the loop", "pattern" => " " * 20, "challenge" => "short" }
      )

      expect(user.recent_performance.first[:completion][:answered])
        .to eq(daily_response.answered_sections.size)
    end
  end

  describe "#recent_performance answered_sections" do
    it "carries the day's answered sections so the prompt can label a skipped one" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {}, "pattern" => {} }, generated_at: Time.current)
      daily_response = DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        ai_review: { "code_review" => { "rating" => "solid" } },
        answers: { "code_review" => "Found the N+1 in the loop", "pattern" => "" }
      )

      expect(user.recent_performance.first[:completion][:skipped_sections]).to eq(daily_response.section_keys - daily_response.answered_sections)
    end
  end

  describe "#recent_performance sections_total" do
    it "reports the historical exercise's own section count" do
      user = User.create!(email: "sections-total@example.com")
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => {}, "pattern" => {}, "challenge" => {}, "plan_review" => {} })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "solid" } },
                            answers: { "code_review" => "a" * 20 })

      expect(user.recent_performance.first[:completion][:total]).to eq(4)
    end
  end

  describe "#recent_performance concepts" do
    it "includes each session's concept_tags map, empty for untagged history" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "solid" } },
                            answers: { "code_review" => "x" * 20 },
                            concept_tags: { "code_review" => "memoization" })

      perf = user.recent_performance
      expect(perf.first[:sections]).to eq([ { key: "code_review", concept: "memoization", ai_rating: "solid" } ])
    end

    it "never yields nil concept_tags (column is NOT NULL with {} default)" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "solid" } },
                            answers: { "code_review" => "x" * 20 })

      expect(user.recent_performance.first[:sections]).to eq([ { key: "code_review", ai_rating: "solid" } ])

      expect {
        DailyResponse.connection.execute(
          "UPDATE daily_responses SET concept_tags = NULL"
        )
      }.to raise_error(ActiveRecord::StatementInvalid, /null value/i)
    end
  end

  describe "#recent_delivered_content scenarios" do
    it "includes each session's scenarios read from the stored problem_set" do
      user = create_user
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current,
        problem_set: {
          "code_review" => { "scenario" => "billing reconciliation" },
          "pattern"     => {},
          "challenge"   => { "scenario" => "search ranking" }
        }
      )
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "x" * 20 })

      expect(user.recent_delivered_content.first[:sections].filter_map { |s| s[:scenario] })
        .to eq([ "billing reconciliation", "search ranking" ])
    end

    it "is nil-safe: yields [] for rows whose problem_set lacks scenario" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "x" * 20 })

      expect(user.recent_delivered_content.first[:sections].filter_map { |s| s[:scenario] }).to eq([])
    end

    it "includes the architecture section's scenario when the third section is architecture" do
      user = create_user
      ex = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
        problem_set: {
          "code_review" => { "scenario" => "billing" },
          "pattern"     => {},
          "architecture" => { "scenario" => "multi-region failover" }
        })
      DailyResponse.create!(user: user, daily_exercise: ex, date: Date.current, answers: {})

      expect(user.recent_delivered_content.first[:sections].filter_map { |s| s[:scenario] }).to eq([ "billing", "multi-region failover" ])
    end

    it "includes a security_review section's scenario in recent_performance's framings" do
      user = create_user
      exercise = DailyExercise.create!(
        user: user, date: Date.current - 1, generated_at: Time.current,
        problem_set: { "security_review" => { "scenario" => "a legacy GraphQL layer needs a fix" } }
      )
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current - 1,
                            answers: { "security_review" => "x" * 20 })

      delivered = user.recent_delivered_content
      expect(delivered.first[:sections].filter_map { |s| s[:scenario] }).to include("a legacy GraphQL layer needs a fix")
    end
  end

  describe "#recent_performance section_ratings" do
    it "surfaces only assessed sections" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {}, "pattern" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 },
                            concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" },
                            ai_review: { "code_review" => { "rating" => "developing" } })

      expect(user.recent_performance.first[:sections]).to eq([ { key: "code_review", concept: "n_plus_one", ai_rating: "developing" } ])
    end

    it "has no performance row when the response was never reviewed" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "x" * 20 },
                            concept_tags: { "code_review" => "n_plus_one" })

      expect(user.recent_performance).to eq([])
    end

    it "leaves a skipped section's grade and concept out of performance" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {}, "pattern" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20, "pattern" => "" },
                            concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" },
                            ai_review: { "code_review" => { "rating" => "developing" },
                                         "pattern"     => { "rating" => "beginner" } })

      entry = user.recent_performance.first
      expect(entry[:sections]).to eq([ { key: "code_review", concept: "n_plus_one", ai_rating: "developing" } ])
      expect(entry[:completion][:skipped_sections]).to eq([ "pattern" ])
    end
  end

  describe "#recent_performance per-section ratings" do
    it "keeps partial completion unknown and projects delivered content independently without keys" do
      user = create_user
      exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, problem_set: {
        "code_review" => { "concept" => "n_plus_one", "scenario" => "billing", "answer_key" => "SECRET" },
        "pattern" => { "concept" => "memoization", "scenario" => [] }
      })
      response = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
        answers: { "code_review" => "RAW ANSWER", "pattern" => "pending" },
        section_ratings: { "code_review" => "right_level", "pattern" => "too_hard" },
        concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" },
        ai_review: { "code_review" => { "rating" => "solid", "summary" => "PRIVATE" } })
      expect(user.recent_performance).to be_empty
      expect(user.recent_delivered_content).to eq([ { date: exercise.date.to_s, sections: [
        { key: "code_review", concept: "n_plus_one", scenario: "billing" }, { key: "pattern", concept: "memoization" }
      ] } ])
      response.update!(submitted_at: Time.current)
      expect(user.recent_performance).to eq([ { date: exercise.date.to_s, sections: [
        { key: "code_review", concept: "n_plus_one", self_rating: "right_level", ai_rating: "solid" }
      ], completion: nil } ])
      response.update_column(:concept_tags, [])
      expect(user.recent_performance.first[:sections].first).not_to have_key(:concept)
    end

    it "emits ratings per assessed section, without a whole-day rating key" do
      user = User.create!(email: "rp@example.com")
      exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current,
        problem_set: { "code_review" => { "concept" => "n_plus_one" }, "pattern" => { "concept" => "memoization" } })
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20 },
        section_ratings: { "code_review" => "right_level" },
        concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" },
        ai_review: { "code_review" => { "rating" => "developing" } })

      entry = user.recent_performance.first
      expect(entry).not_to have_key(:rating)
      expect(entry[:sections]).to eq([ { key: "code_review", concept: "n_plus_one", self_rating: "right_level", ai_rating: "developing" } ])
    end

    it "omits a skipped section's stored self-rating" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => {}, "pattern" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "solid" } },
                            answers: { "code_review" => "x" * 20, "pattern" => "" },
                            section_ratings: { "code_review" => "right_level", "pattern" => "too_easy" },
                            concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization" })

      expect(user.recent_performance.first[:sections]).to eq([
        { key: "code_review", concept: "n_plus_one", self_rating: "right_level", ai_rating: "solid" }
      ])
    end
  end

  describe "#recent_exercise_history" do
    let(:user) { User.create!(email: "history@example.com") }

    def exercise_on(date, keys, answers: nil)
      problem_set = keys.index_with { { "question" => "q" } }
      exercise = DailyExercise.create!(user: user, date: date, language: "ruby_rails",
                                       generated_at: Time.current, problem_set: problem_set)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: date, answers: answers) if answers
      exercise
    end

    it "keeps unopened delivery separate from completion" do
      exercise_on(Date.current - 1, %w[code_review pattern])

      expect(user.recent_exercise_history(limit: 5).first.section_keys).to eq(%w[code_review pattern])
      expect(CompetencyGate::Evidence.new(user).to_a).to be_empty
    end

    it "preserves history entries constructed without host metadata" do
      entry = ExerciseHistoryEntry.new(section_keys: %w[pattern], delivered_section_keys: %w[pattern], dropped: 0)

      expect(entry.planning_host_keys).to be_nil
      expect(entry.schedule_sequence).to be_nil
    end

    it "projects delivered planning hosts using each kind's persisted-section evidence rule" do
      bug = exercise_on(Date.yesterday, %w[code_review pattern])
      bug.update!(problem_set: { "code_review" => { "purpose" => "Find the trap" }, "pattern" => {} },
        dropped_sections: %w[challenge])
      exercise_on(Date.current - 2, %w[code_review])
      exercise_on(Date.current - 3, %w[code_review]).update!(problem_set: { "code_review" => { "purpose" => nil } })

      entries = user.recent_exercise_history(limit: 5)

      expect(entries.first.delivered_section_keys).to eq(%w[code_review pattern])
      expect(entries.first.planning_host_keys).to eq(%w[pattern])
      expect(entries.second.planning_host_keys).to eq(%w[code_review])
      expect(entries.last.planning_host_keys).to eq([])
      expect(entries.map(&:schedule_sequence)).to eq([ nil, nil, nil ])
    end

    it "carries the stored schedule sequence without synthesizing a legacy sequence" do
      exercise = exercise_on(Date.yesterday, %w[pattern])
      exercise.update!(plan_notes: { "practice_schedule" => {
        "version" => 3, "policy" => 2, "sequence" => 7, "initial_ready" => false,
        "regular_kinds" => %w[code_review design_comparison], "selected_kinds" => %w[pattern],
        "assignments" => {}, "continuation" => { "kind_service" => {}, "service" => {} }
      } })

      expect(user.recent_exercise_history(limit: 5).sole.schedule_sequence).to eq(7)
    end

    it "reads at least two eligible kind rotations in the planned language" do
      stub_const("SectionRotation::LOOKBACK", 1)
      pool_size = KindPreferences.for(user).offered(daily: DailyKinds.for(user)).size
      expect(user).to receive(:recent_exercise_history)
        .with(limit: [ SectionRotation::LOOKBACK, 2 * pool_size ].max, language: "javascript").and_call_original

      DailyPlan.for(user, language: "javascript")
    end

    it "does not turn a draft's answers into completion" do
      exercise_on(Date.current - 1, %w[code_review pattern],
                  answers: { "code_review" => "a real answer well past ten characters" })

      expect(CompetencyGate::Evidence.new(user).to_a).to be_empty
    end

    it "backfills qualified completion past drafts and pending answers, ignoring skipped walkthroughs" do
      old = exercise_on(Date.current - 30, %w[code_review pattern], answers: { "code_review" => "x" })
      old.daily_response.update!(submitted_at: Time.current, ai_review: { "code_review" => { "rating" => "strong" } })
      21.times do |i|
        row = exercise_on(Date.current - i - 1, %w[code_review pattern], answers: { "code_review" => "x", "pattern" => "y" })
        row.daily_response.update!(submitted_at: Time.current, ai_review: { "code_review" => { "rating" => "solid" } })
      end
      expect(CompetencyGate::Evidence.new(user).map { |day| day.completion.answered }).to eq([ 1 ])
      expect(user.recent_exercise_history(limit: 20).size).to eq(20)
      old.update_column(:dropped_sections, "bad")
      expect(CompetencyGate::Evidence.new(user).map { |day| day.completion.answered }).to eq([ 1 ])
    end

    it "keeps plan size unchanged when a draft is edited" do
      3.times do |i|
        row = exercise_on(Date.current - i - 2, %w[code_review pattern], answers: { "code_review" => "x" })
        row.daily_response.update!(submitted_at: Time.current, ai_review: { "code_review" => { "rating" => "solid" } })
      end
      today = exercise_on(Date.current, %w[code_review pattern], answers: { "code_review" => "x" })
      today.update!(plan_notes: { "size" => 2, "size_reason" => "completion" })
      before = DailyPlan.size_for(user)
      today.daily_response.update!(answers: { "code_review" => "changed", "pattern" => "y" },
                                   section_ratings: { "pattern" => "too_hard" })
      expect(DailyPlan.size_for(user)).to eq(before)
    end

    it "excludes today, which has had no chance to be answered" do
      exercise_on(Date.current, %w[code_review pattern])
      exercise_on(Date.current - 1, %w[code_review challenge])

      expect(user.recent_exercise_history(limit: 5).map(&:section_keys))
        .to eq([ %w[code_review challenge] ])
    end

    it "returns newest first" do
      exercise_on(Date.current - 1, %w[code_review pattern])
      exercise_on(Date.current - 2, %w[code_review challenge])

      expect(user.recent_exercise_history(limit: 5).first.section_keys).to eq(%w[code_review pattern])
    end
  end

  describe "#concepts_needing_reinforcement" do
    it "ignores a draft's too-hard rating" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "n_plus_one" })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "flags a concept the AI rated beginner/developing even when the self-rating was favorable (the core gap this fix closes)" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "right_level" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "developing" } })

      expect(user.concepts_needing_reinforcement).to eq([ { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard" } ])
    end

    it "skips a tagged concept that is no longer in its bucket's vocabulary, so it can't reinforce forever and block a retention check" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "developing" } },
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "retired_concept" })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "does not let an out-of-vocabulary occurrence hide an older one in a bucket where the name is still valid" do
      user = create_user
      older = DailyExercise.create!(user: user, date: Date.current - 1, language: "ruby_rails",
                                    problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: older, date: Date.current - 1, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "developing" } },
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "n_plus_one" })

      newer = DailyExercise.create!(user: user, date: Date.current, language: "javascript",
                                    problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: newer, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "strong" } },
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_easy" },
                            concept_tags: { "code_review" => "n_plus_one" })

      expect(user.concepts_needing_reinforcement).to eq([ { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard" } ])
    end

    it "keeps reinforcing when self-rating is unfavorable even if the AI review was favorable" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "solid" } })

      expect(user.concepts_needing_reinforcement).to eq([ { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard" } ])
    end

    it "excludes a concept once both self-rating and AI review explicitly agree it's solid" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_easy" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "strong" } })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "does not infer struggle from a submitted answer awaiting review" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "right_level" },
                            concept_tags: { "code_review" => "n_plus_one" })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "excludes a concept with no self-rating and no AI review at all, same as an unrated concept today" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "x" * 20 },
                            concept_tags: { "code_review" => "n_plus_one" })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "resolves each concept on its most recent occurrence, ignoring older history" do
      user = create_user
      older_exercise = DailyExercise.create!(user: user, date: Date.current - 1,
                                              problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: older_exercise, date: Date.current - 1, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "beginner" } })

      newer_exercise = DailyExercise.create!(user: user, date: Date.current,
                                              problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: newer_exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_easy" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "strong" } })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "excludes the 'other' sentinel concept, even when unfavorable, since it isn't in any real vocabulary" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            ai_review: { "code_review" => { "rating" => "developing" } },
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                            concept_tags: { "code_review" => "other" })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "does not flag a concept whose only occurrence was a skipped section" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "beginner" } })

      expect(user.concepts_needing_reinforcement).to eq([])
    end

    it "lets an older answered occurrence decide when the newer one was skipped" do
      user = create_user
      older = DailyExercise.create!(user: user, date: Date.current - 2, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: older, date: Date.current - 2, submitted_at: Time.current,
                            answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "right_level" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "strong" } })
      newer = DailyExercise.create!(user: user, date: Date.current - 1, problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: newer, date: Date.current - 1, submitted_at: Time.current,
                            answers: { "code_review" => "" },
                            concept_tags: { "code_review" => "n_plus_one" },
                            ai_review: { "code_review" => { "rating" => "beginner" } })

      expect(user.concepts_needing_reinforcement).to eq([])
    end
  end

  describe "#concepts_needing_reinforcement with tiers" do
    let(:user) { User.create!(email: "cn@example.com") }

    def reinforce_response(concept:, self_rating:, ai_rating:, date:)
      exercise = user.daily_exercises.create!(date: date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "concept" => concept } })
      response = user.daily_responses.create!(daily_exercise: exercise, date: date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => self_rating },
        concept_tags: { "code_review" => concept },
        ai_review: { "code_review" => { "rating" => ai_rating } })
      apply_mastery_review!(response, sections: response.concept_tags.keys, apply_session_countdown: true)
      response
    end

    it "annotates each concept with its tier and excludes mastered concepts" do
      reinforce_response(concept: "n_plus_one", self_rating: "too_hard", ai_rating: "developing", date: Date.current)
      reinforce_response(concept: "memoization", self_rating: "right_level", ai_rating: "strong", date: Date.current - 1)

      result = user.concepts_needing_reinforcement
      expect(result).to include(concept: "n_plus_one", bucket: "ruby_rails", tier: "standard")
      expect(result.map { |h| h[:concept] }).not_to include("memoization")
    end

    it "excludes paused concepts entirely" do
      reinforce_response(concept: "n_plus_one", self_rating: "too_hard", ai_rating: "developing", date: Date.current)
      user.concept_masteries.find_by(concept: "n_plus_one").update!(tier: :paused, cooldown_remaining: 2)

      expect(user.concepts_needing_reinforcement.map { |h| h[:concept] }).not_to include("n_plus_one")
    end
  end

  describe "#concepts_needing_reinforcement with bucket filters" do
    let(:user) { User.create!(email: "bucket-filter@example.com") }

    def submit_response(concept:, section:, language: "ruby_rails", self_rating: "too_hard", ai_rating: "developing")
      # Strictly decreasing dates, since DailyExercise dates are unique per user.
      @next_response_date ||= Date.current
      @next_response_date -= 1
      exercise = DailyExercise.create!(
        user: user, date: @next_response_date, generated_at: Time.current, language: language,
        problem_set: { section => { "concept" => concept } }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { section => "x" * 20 },
        section_ratings: { section => self_rating },
        concept_tags: { section => concept },
        ai_review: { section => { "rating" => ai_rating } }
      )
    end

    it "backfills older weak evidence past pending answers without resolving their concepts" do
      21.times { submit_response(concept: "n_plus_one", section: "code_review", ai_rating: nil) }
      submit_response(concept: "n_plus_one", section: "code_review")

      expect(user.concepts_needing_reinforcement(limit: 1)).to eq([
        { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard" }
      ])
    end

    it "filters the requested bucket before consuming the response window" do
      submit_response(concept: "n_plus_one", section: "code_review")
      submit_response(concept: "scope_creep", section: "plan_review")

      expect(user.concepts_needing_reinforcement(limit: 1, bucket: "plan_review").pluck(:concept)).to eq([ "scope_creep" ])
    end

    it "does not let a pending section on a partial day hide older favourable evidence" do
      pending = submit_response(concept: "n_plus_one", section: "code_review", ai_rating: nil)
      pending.daily_exercise.update!(problem_set: pending.daily_exercise.problem_set.merge("pattern" => { "concept" => "memoization" }))
      pending.update!(answers: pending.answers.merge("pattern" => "x"),
                      concept_tags: pending.concept_tags.merge("pattern" => "memoization"),
                      ai_review: pending.ai_review.merge("pattern" => { "rating" => "developing" }))
      submit_response(concept: "n_plus_one", section: "code_review", self_rating: "right_level", ai_rating: "strong")
      submit_response(concept: "n_plus_one", section: "code_review")

      expect(user.concepts_needing_reinforcement.pluck(:concept)).to eq([ "memoization" ])
    end

    it "loads mastery tiers in one batch instead of per occurrence" do
      submit_response(concept: "n_plus_one", section: "code_review")
      submit_response(concept: "scope_creep", section: "plan_review")
      queries = []
      subscriber = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].include?('FROM "concept_masteries"') }
      ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { user.concepts_needing_reinforcement }
      expect(queries.size).to eq(2)
    end

    it "with bucket:, includes only concepts from that bucket" do
      submit_response(concept: "scope_creep", section: "plan_review")
      submit_response(concept: "n_plus_one", section: "code_review")

      result = user.concepts_needing_reinforcement(bucket: "plan_review")
      expect(result.map { |h| h[:concept] }).to eq([ "scope_creep" ])
    end

    it "with exclude_buckets:, drops concepts from those buckets" do
      submit_response(concept: "scope_creep", section: "plan_review")
      submit_response(concept: "n_plus_one", section: "code_review")

      result = user.concepts_needing_reinforcement(exclude_buckets: %w[plan_review ambiguity_hunt])
      expect(result.map { |h| h[:concept] }).to eq([ "n_plus_one" ])
    end

    it "with neither filter, behaves exactly as before" do
      submit_response(concept: "scope_creep", section: "plan_review")
      submit_response(concept: "n_plus_one", section: "code_review")

      result = user.concepts_needing_reinforcement
      expect(result.map { |h| h[:concept] }).to match_array(%w[scope_creep n_plus_one])
    end
  end

  describe "#concepts_due_for_retention_check_in" do
    let(:user) { User.create!(email: "due@example.com") }

    def mastery(concept:, bucket:, due_on:)
      user.concept_masteries.create!(concept: concept, language: bucket, tier: :standard,
                                     mastered_at: 1.month.ago,
                                     retention_interval_days: 7,
                                     next_retention_check_on: due_on)
    end

    it "returns every due concept in the buckets given, and nothing else" do
      mastery(concept: "n_plus_one",         bucket: "ruby_rails",   due_on: Date.current - 3)
      mastery(concept: "service_boundaries", bucket: "architecture", due_on: Date.current)
      mastery(concept: "closures",           bucket: "javascript",   due_on: Date.current - 5)
      mastery(concept: "memoization",        bucket: "ruby_rails",   due_on: Date.current + 4)

      result = user.concepts_due_for_retention_check_in(%w[ruby_rails architecture])
      expect(result.map(&:concept)).to match_array(%w[n_plus_one service_boundaries])
    end

    it "excludes concepts with no schedule" do
      user.concept_masteries.create!(concept: "caching", language: "ruby_rails", tier: :standard)
      expect(user.concepts_due_for_retention_check_in(%w[ruby_rails])).to be_empty
    end

    it "excludes a concept no longer in the bucket's vocabulary" do
      mastery(concept: "memoization",     bucket: "ruby_rails", due_on: Date.current - 3)
      mastery(concept: "retired_concept", bucket: "ruby_rails", due_on: Date.current - 30)

      expect(user.concepts_due_for_retention_check_in(%w[ruby_rails]).map(&:concept)).to eq(%w[memoization])
    end
  end

  describe "#concepts_overdue_for_retention_check" do
    let(:user) { User.create!(email: "overdue@example.com") }

    def mastery(concept:, bucket: "ruby_rails", due_on:, interval: 7)
      user.concept_masteries.create!(concept: concept, language: bucket, tier: :standard,
                                     mastered_at: 1.month.ago,
                                     retention_interval_days: interval,
                                     next_retention_check_on: due_on)
    end

    it "excludes a concept that is due but has not crossed its own interval's overdue threshold" do
      mastery(concept: "memoization", due_on: Date.current - 2, interval: 7)
      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails")).to be_empty
    end

    it "includes a concept once it is overdue by its own full interval" do
      mastery(concept: "memoization", due_on: Date.current - 8, interval: 7)
      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails").map(&:concept)).to eq(%w[memoization])
    end

    # Real vocabulary names: the query filters on membership, so invented names would pass for the wrong reason.
    it "scales the threshold with each concept's own interval, not a flat number" do
      mastery(concept: "memoization", due_on: Date.current - 8, interval: 7)
      mastery(concept: "n_plus_one",  due_on: Date.current - 8, interval: 28)
      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails").map(&:concept)).to eq(%w[memoization])
    end

    it "excludes rows with a null retention_interval_days even when next_retention_check_on is far in the past" do
      user.concept_masteries.create!(concept: "indexing", language: "ruby_rails", tier: :standard,
                                     mastered_at: 1.month.ago,
                                     retention_interval_days: nil,
                                     next_retention_check_on: Date.current - 100)
      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails")).to be_empty
    end

    it "excludes a concept no longer in the bucket's vocabulary, however overdue" do
      mastery(concept: "retired_concept", due_on: Date.current - 90, interval: 7)

      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails")).to be_empty
    end

    it "filters by bucket" do
      mastery(concept: "closures", bucket: "javascript", due_on: Date.current - 8, interval: 7)
      expect(user.concepts_overdue_for_retention_check(bucket: "ruby_rails")).to be_empty
      expect(user.concepts_overdue_for_retention_check(bucket: "javascript").map(&:concept)).to eq(%w[closures])
    end
  end

  describe "#language_for_today" do
    it "returns ruby_rails unchanged when the preference is ruby_rails" do
      user = create_user
      expect(user.language_for_today).to eq("ruby_rails")
    end

    it "returns javascript unchanged when the preference is javascript" do
      user = User.create!(email: "js@example.com", language: "javascript")
      expect(user.language_for_today).to eq("javascript")
    end

    it "defaults mixed to ruby_rails when there is no prior exercise" do
      user = User.create!(email: "mixed@example.com", language: "mixed")
      expect(user.language_for_today).to eq("ruby_rails")
    end

    it "flips from ruby_rails to javascript for mixed users based on the most recent prior exercise" do
      user = User.create!(email: "mixed2@example.com", language: "mixed")
      DailyExercise.create!(user: user, date: Date.yesterday, problem_set: { "code_review" => {} },
                            generated_at: Time.current, language: "ruby_rails")

      expect(user.language_for_today).to eq("javascript")
    end

    it "flips from javascript to ruby_rails for mixed users based on the most recent prior exercise" do
      user = User.create!(email: "mixed3@example.com", language: "mixed")
      DailyExercise.create!(user: user, date: Date.yesterday, problem_set: { "code_review" => {} },
                            generated_at: Time.current, language: "javascript")

      expect(user.language_for_today).to eq("ruby_rails")
    end

    it "ignores today's own exercise row when resolving alternation (regenerate-safe)" do
      user = User.create!(email: "mixed4@example.com", language: "mixed")
      DailyExercise.create!(user: user, date: 2.days.ago.to_date, problem_set: { "code_review" => {} },
                            generated_at: Time.current, language: "ruby_rails")
      DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} },
                            generated_at: Time.current, language: "javascript")

      expect(user.language_for_today).to eq("javascript")
    end
  end

  describe "#effective_time_zone and time_zone validation" do
    it "returns the stored zone when set" do
      user = create_user
      user.time_zone = "America/Los_Angeles"
      expect(user.effective_time_zone).to eq("America/Los_Angeles")
    end

    it "falls back to America/New_York when the zone is blank" do
      user = create_user
      user.time_zone = nil
      expect(user.effective_time_zone).to eq("America/New_York")
    end

    it "accepts an IANA zone name and a Rails friendly name, and nil" do
      expect(User.new(email: "z1@example.com", time_zone: "America/Chicago")).to be_valid
      expect(User.new(email: "z2@example.com", time_zone: "Pacific Time (US & Canada)")).to be_valid
      expect(User.new(email: "z3@example.com", time_zone: nil)).to be_valid
    end

    it "accepts IANA zones outside Rails' MAPPING subset (regression: Alaska/Michigan browsers and manual select)" do
      expect(User.new(email: "z5@example.com", time_zone: "America/Anchorage")).to be_valid
      expect(User.new(email: "z6@example.com", time_zone: "America/Detroit")).to be_valid
    end

    it "rejects a garbage zone" do
      user = User.new(email: "z4@example.com", time_zone: "Mars/Phobos")
      expect(user).not_to be_valid
      expect(user.errors[:time_zone]).to be_present
    end
  end

  describe "provider keys" do
    it "keeps a key per provider and reads the one in use" do
      user = create_user
      user.store_api_key("sk-ant-one", provider: "anthropic")
      user.store_api_key("sk-proj-two", provider: "openai")
      user.save!

      user.reload
      expect(user.api_key).to eq("sk-proj-two")
      expect(user.stored_providers).to eq(%w[anthropic openai])
      user.update!(provider: "anthropic")
      expect(user.api_key).to eq("sk-ant-one")
    end

    it "lists stored providers in registry order whatever order they were saved in" do
      user = create_user
      user.store_api_key("sk-proj-two", provider: "openai")
      user.store_api_key("AIzaThree", provider: "gemini")
      user.store_api_key("sk-ant-one", provider: "anthropic")

      expect(user.stored_providers).to eq(AiProvider.keys & %w[anthropic gemini openai])
    end

    it "refuses selecting a provider with no stored key" do
      user = create_user
      user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-one" })

      expect(user.update(provider: "openai")).to be false
      expect(user.errors[:provider]).to include("has no stored key")
    end

    it "refuses a key under an unknown provider or a blank key" do
      user = create_user

      expect(user.update(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-one", "mistral" => "m" })).to be false
      expect(user.errors[:api_keys]).to include("names an unknown provider: mistral")
      expect(user.update(provider: "anthropic", api_keys: { "anthropic" => " " })).to be false
      expect(user.errors[:api_keys]).to include("has a blank key for anthropic")
    end

    it "stores no keys as nil, so the batch's has-a-key query skips the account" do
      user = create_user
      user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-one" })
      user.update!(api_keys: {})

      expect(user.reload.api_keys).to be_nil
      expect(User.where.not(api_keys: nil)).not_to include(user)
    end
  end

  describe "#skill_level" do
    it "starts a new account at junior" do
      expect(create_user.reload.skill_level).to eq("junior")
    end

    it "accepts mid-level" do
      expect(create_user.update(skill_level: "mid_level")).to be(true)
    end
  end

  describe "#provider_label" do
    it "returns Claude for the anthropic provider" do
      user = create_user
      user.provider = "anthropic"
      expect(user.provider_label).to eq("Claude")
    end

    it "returns Gemini for the gemini provider" do
      user = create_user
      user.provider = "gemini"
      expect(user.provider_label).to eq("Gemini")
    end

    it "returns GPT for the openai provider" do
      user = create_user
      user.provider = "openai"
      expect(user.provider_label).to eq("GPT")
    end

    it "falls back to AI when the provider is nil" do
      user = create_user
      user.provider = nil
      expect(user.provider_label).to eq("AI")
    end

    it "falls back to AI, never a missing translation, for an unexpected provider value (e.g. legacy data)" do
      user = create_user
      user.provider = "mistral"
      expect(user.provider_label).to eq("AI")
    end
  end

  describe "columns" do
    it "has none of the Devise columns, and has the authenticator, challenge and session columns" do
      expect(User.column_names & %w[encrypted_password reset_password_token reset_password_sent_at
                                    confirmation_token confirmed_at confirmation_sent_at otp_required_for_login]).to be_empty
      expect(User.column_names).to include("otp_secret", "consumed_timestep", "otp_backup_codes", "two_factor_enabled_at",
                                           "second_factor_challenge_at", "second_factor_challenge_failures",
                                           "second_factor_failures", "second_factor_failures_since", "sessions_valid_after")
    end
  end

  describe "the authenticator" do
    it "leaves the authenticator's constants and outcome type to User::Authenticator" do
      on_user = %i[Outcome SECOND_FACTOR_DAILY_FAILURES SECOND_FACTOR_FAILURE_WINDOW SECOND_FACTOR_CHALLENGE_FAILURES
                   SECOND_FACTOR_CHALLENGE_LIFETIME DOUBLE_TAP_WINDOW RECOVERY_CODE_COUNT RECOVERY_CODE_LENGTH
                   RECOVERY_CODE_ALPHABET RECOVERY_CODE_SHAPE TOTP_ISSUER TOTP_INTERVAL]

      expect(on_user.select { |name| User.const_defined?(name) }).to be_empty
      expect(User::Authenticator.constants(false)).to include(:Outcome, :DAILY_FAILURES, :FAILURE_WINDOW, :CHALLENGE_FAILURES,
                                                              :CHALLENGE_LIFETIME, :DOUBLE_TAP_WINDOW, :RECOVERY_CODE_COUNT,
                                                              :RECOVERY_CODE_LENGTH, :RECOVERY_CODE_ALPHABET,
                                                              :RECOVERY_CODE_SHAPE, :TOTP_ISSUER, :TOTP_INTERVAL)
    end

    it "works on this same record, so a change shows on it without a reload" do
      user = create_user
      secret = User::Authenticator.new_secret

      user.authenticator.enable!(current_totp(secret), secret: secret)

      expect(user.two_factor_enabled?).to be(true)
    end

    it "hands each sign-in and account call to the authenticator unchanged" do
      user = create_user
      authenticator = instance_double(User::Authenticator)
      allow(user).to receive(:authenticator).and_return(authenticator)
      block = proc { }
      calls = {
        two_factor_enabled?: [ :enabled?, [], {} ], sign_in_factor: [ :sign_in_factor, [], {} ],
        emailed_code_signs_in?: [ :emailed_code_signs_in?, [], {} ],
        recovery_codes_remaining: [ :recovery_codes_remaining, [], {} ],
        authenticator_uri: [ :provisioning_uri, [ "SECRET" ], {} ],
        enable_second_factor!: [ :enable!, [ "123456" ], { secret: "SECRET" } ],
        disable_second_factor!: [ :disable!, [ "123456" ], {} ],
        regenerate_recovery_codes!: [ :regenerate_recovery_codes!, [ "123456" ], {} ],
        issue_second_factor_challenge!: [ :issue_challenge!, [], {} ],
        second_factor_challenge_open?: [ :challenge_open?, [ "stamp" ], {} ]
      }

      calls.each do |user_method, (authenticator_method, args, kwargs)|
        expected = args.empty? && kwargs.empty? ? [ no_args ] : [ *args, **kwargs ]
        allow(authenticator).to receive(authenticator_method).with(*expected).and_return(user_method)
        expect(user.public_send(user_method, *args, **kwargs)).to eq(user_method)
      end
      allow(authenticator).to receive(:answer_challenge!).with("123456", issued_at: "stamp") { |*, &given| given }
      expect(user.answer_second_factor_challenge!("123456", issued_at: "stamp", &block)).to be(block)
    end
  end

  describe "#anonymize!" do
    it "replaces or clears every identifying field" do
      user = create_user(email: "real@example.com")
      user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-secret" })
      user.generate_login_code!

      expect(user.anonymize!).to be true

      user.reload
      expect(user.email).to eq("deleted-user-#{user.id}@anonymized.local")
      expect(user.api_key).to be_nil
      expect(user.login_code_digest).to be_nil
      expect(user.login_code_sent_at).to be_nil
      expect(user.anonymized_at).to be_present
      expect(user).to be_anonymized
    end

    it "clears an authenticator left from the Devise sign-in" do
      user = create_user
      user.update_columns(otp_secret: "stored-ciphertext", consumed_timestep: 59_000_000, otp_backup_codes: [ "digest" ],
                          two_factor_enabled_at: 1.day.ago, sessions_valid_after: 1.day.ago,
                          second_factor_challenge_at: 1.minute.ago, second_factor_failures_since: 1.hour.ago,
                          second_factor_challenge_failures: 2, second_factor_failures: 3)

      user.anonymize!

      expect(user.reload.attributes.values_at("otp_secret", "consumed_timestep", "otp_backup_codes", "two_factor_enabled_at",
                                              "sessions_valid_after", "second_factor_challenge_at",
                                              "second_factor_failures_since")).to all(be_nil)
      expect(user.attributes.values_at("second_factor_challenge_failures", "second_factor_failures")).to eq([ 0, 0 ])
      expect(user).to have_attributes(User::Authenticator::ERASED_ON_ACCOUNT_DELETION)
    end

    it "stops push reminders and drops the endpoints they would reach" do
      user = create_user
      user.update!(reminder_level: :ready)
      PushSubscription.register!(user: user, endpoint: "https://push.example.com/x", p256dh_key: "p", auth_key: "a")

      user.anonymize!

      expect(user.reload.reminders_none?).to be(true)
      expect(user.push_subscriptions).to be_empty
    end

    it "keeps non-identifying fields for aggregate stats" do
      user = create_user
      user.update!(provider: "gemini", time_zone: "America/Chicago",
                   language: "javascript", skill_level: "principal_engineer",
                   focus_areas: [ "testing" ])

      user.anonymize!

      user.reload
      expect(user.provider).to eq("gemini")
      expect(user.time_zone).to eq("America/Chicago")
      expect(user.language).to eq("javascript")
      expect(user.skill_level).to eq("principal_engineer")
      expect(user.focus_areas).to eq([ "testing" ])
    end

    it "is a safe no-op when called a second time" do
      user = create_user
      user.anonymize!
      first_stamp = user.reload.anonymized_at

      expect(user.anonymize!).to be false

      user.reload
      expect(user.anonymized_at).to eq(first_stamp)
      expect(user.email).to eq("deleted-user-#{user.id}@anonymized.local")
    end

    it "leaves exercise history, responses and usage fully intact" do
      user = create_user
      exercise = DailyExercise.create!(user: user, date: Date.current,
                                       problem_set: { "code_review" => { "question" => "Find the bug" } },
                                       generated_at: Time.current)
      response = DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                                       answers: { "code_review" => "N+1 query in the loop" },
                                       concept_tags: { "code_review" => "n_plus_one" },
                                       ai_review: { "code_review" => { "rating" => "solid" } },
                                       section_ratings: { "code_review" => "right_level" },
                                       submitted_at: Time.current)
      usage = ApiUsage.create!(user: user, tokens_in: 100, tokens_out: 50,
                               purpose: "generate_exercise", date: Date.current)

      expect { user.anonymize! }.not_to change(DailyResponse, :count)

      expect(exercise.reload.user_id).to eq(user.id)
      expect(response.reload.user_id).to eq(user.id)
      expect(response.answers).to eq({ "code_review" => "N+1 query in the loop" })
      expect(response.concept_tags).to eq({ "code_review" => "n_plus_one" })
      expect(response.ai_review).to eq({ "code_review" => { "rating" => "solid" } })
      expect(usage.reload.user_id).to eq(user.id)
      expect(ApiUsage.where(user_id: user.id).count).to eq(1)
    end
  end

  describe "the generation claim" do
    let(:user) { User.create!(email: "generating@example.com") }

    it "is held from the moment it is taken until its token releases it" do
      token = user.claim_generating!

      expect(user.reload.generating_since).to eq(token)
      expect(user).to be_generating
      expect(User.find(user.id).claim_generating!).to be_nil

      user.release_generating!(token)
      expect(user.reload).not_to be_generating
    end

    it "goes stale once its window has passed, so a crashed worker's claim can be taken" do
      user.update_column(:generating_since, (User::GENERATION_STALE_AFTER - 1.second).ago)
      expect(user.reload.claim_generating!).to be_nil

      user.update_column(:generating_since, (User::GENERATION_STALE_AFTER + 1.second).ago)
      expect(user.reload.claim_generating!).to be_present
    end

    it "outlasts the provider calls by the write margin, so a worst-case job still holds it while it commits" do
      expect(User::GENERATION_STALE_AFTER).to eq(CallProfiles::JUDGED_GENERATION_BUDGET.seconds + DailyExercise::WRITE_MARGIN)

      user.update_column(:generating_since, (CallProfiles::JUDGED_GENERATION_BUDGET.seconds + 1.second).ago)
      expect(user.reload).to be_generating
      expect(user.claim_generating!).to be_nil
    end
  end

  describe "#paused_generation_at?" do
    it "is false when paused_generation_at is nil" do
      user = User.new(paused_generation_at: nil)
      expect(user.paused_generation_at?).to be false
    end

    it "is true when paused_generation_at is set" do
      user = User.new(paused_generation_at: Time.current)
      expect(user.paused_generation_at?).to be true
    end
  end

  describe "#generation_failed_today?" do
    let(:user) { User.create!(email: "failed-today@example.com", time_zone: "America/Los_Angeles") }

    it "is true only when the last generation failure is dated today" do
      expect(user.generation_failed_today?).to be(false)

      user.update!(last_generation_error_date: Date.current)
      expect(user.generation_failed_today?).to be(true)

      user.update!(last_generation_error_date: Date.current - 1)
      expect(user.generation_failed_today?).to be(false)
    end

    it "reads today in the zone the request runs in" do
      travel_to(Time.utc(2026, 11, 4, 5, 0)) do
        user.update!(last_generation_error_date: Date.new(2026, 11, 3))

        expect(Time.use_zone("America/Los_Angeles") { user.generation_failed_today? }).to be(true)
        expect(Time.use_zone("UTC") { user.generation_failed_today? }).to be(false)
      end
    end
  end

  describe "#current_exercise" do
    include ActiveSupport::Testing::TimeHelpers

    let(:user) { User.create!(email: "viewer@example.com", time_zone: "UTC") }

    def exercise_on(date) = user.daily_exercises.create!(date: date, generated_at: Time.current, problem_set: { "code_review" => { "question" => "q" } })

    it "reads today's set first" do
      travel_to(Time.utc(2026, 7, 22, 12)) do
        today = exercise_on(Date.current)
        expect(user.current_exercise).to eq(today)
      end
    end

    it "reads a paused user's held set when there is none today, without moving it" do
      travel_to(Time.utc(2026, 7, 22, 12)) do
        held = exercise_on(Date.current - 1)
        user.update!(paused_generation_at: 2.days.ago)

        expect(user.current_exercise).to eq(held)
        expect(held.reload.date).to eq(Date.current - 1)
      end
    end

    it "is nil with no set today and nothing held" do
      expect(user.current_exercise).to be_nil
    end

    it "leaves the held set out when told to" do
      travel_to(Time.utc(2026, 7, 22, 12)) do
        exercise_on(Date.current - 1)
        user.update!(paused_generation_at: 2.days.ago)

        expect(user.current_exercise(held: false)).to be_nil
      end
    end

    describe "for a running account with no set today" do
      def respond_to_set(exercise, submitted_at:)
        user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: { "code_review" => "a" * 20 },
                                     submitted_at: submitted_at)
      end

      it "reads the newest earlier set while it is unsubmitted, where it sits" do
        travel_to(Time.utc(2026, 7, 22, 2)) do
          exercise_on(Date.current - 2)
          open_set = exercise_on(Date.current - 1)

          expect(user.current_exercise(held: false)).to eq(open_set)
          expect(open_set.reload.date).to eq(Date.current - 1)
        end
      end

      it "keeps reading it once it was submitted late, today" do
        travel_to(Time.utc(2026, 7, 22, 2)) do
          late = exercise_on(Date.current - 1)
          respond_to_set(late, submitted_at: Time.current)

          expect(user.current_exercise).to eq(late)
        end
      end

      it "reads nothing once that set was submitted on its own day" do
        travel_to(Time.utc(2026, 7, 22, 2)) do
          on_time = exercise_on(Date.current - 1)
          respond_to_set(on_time, submitted_at: 3.hours.ago)

          expect(user.current_exercise).to be_nil
        end
      end

      it "never reads past an older unsubmitted set to a newer submitted one" do
        travel_to(Time.utc(2026, 7, 22, 2)) do
          exercise_on(Date.current - 2)
          respond_to_set(exercise_on(Date.current - 1), submitted_at: 3.hours.ago)

          expect(user.current_exercise).to be_nil
        end
      end

      it "reads today's set once a newer set exists" do
        travel_to(Time.utc(2026, 7, 22, 9)) do
          exercise_on(Date.current - 1)
          today = exercise_on(Date.current)

          expect(user.current_exercise).to eq(today)
        end
      end
    end
  end

  describe "#resume_generation!" do
    include ActiveSupport::Testing::TimeHelpers

    let(:wednesday) { Time.utc(2026, 7, 22, 12) }

    let(:user) { User.create!(email: "resumer@example.com", time_zone: "UTC") }

    def pause_on(date)
      user.update!(paused_generation_at: date.in_time_zone(user.effective_time_zone) + 9.hours)
    end

    def exercise_on(date, **attrs)
      user.daily_exercises.create!(date: date, generated_at: Time.current,
                                   problem_set: { "code_review" => { "question" => "q" } }, **attrs)
    end

    it "clears the pause and re-dates the held exercise to today" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1)
        pause_on(Date.current - 1)

        expect(user.resume_generation!).to eq(held)
        expect(user.reload.paused_generation_at).to be_nil
        expect(held.reload.date).to eq(Date.current)
      end
    end

    it "moves the draft response with its exercise" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1)
        draft = user.daily_responses.create!(daily_exercise: held, date: Date.current - 1,
                                             answers: { "code_review" => "a partial answer here" })
        pause_on(Date.current - 1)

        user.resume_generation!

        expect(draft.reload.date).to eq(Date.current)
        expect(held.reload.daily_response).to eq(draft)
        expect(user.daily_responses.count).to eq(1)
      end
    end

    it "leaves a submitted exercise where it is" do
      travel_to(wednesday) do
        submitted = exercise_on(Date.current - 1)
        user.daily_responses.create!(daily_exercise: submitted, date: Date.current - 1,
                                     submitted_at: Time.current, answers: {})
        pause_on(Date.current - 1)

        expect(user.resume_generation!).to be_nil
        expect(submitted.reload.date).to eq(Date.current - 1)
      end
    end

    it "leaves an exercise abandoned before the pause where it is" do
      travel_to(wednesday) do
        abandoned = exercise_on(Date.current - 2)
        pause_on(Date.current - 1)

        expect(user.resume_generation!).to be_nil
        expect(abandoned.reload.date).to eq(Date.current - 2)
        expect(user.reload.paused_generation_at).to be_nil
      end
    end

    it "does not overwrite a set generated explicitly today while paused" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1)
        today = exercise_on(Date.current)
        pause_on(Date.current - 1)

        expect(user.resume_generation!).to be_nil
        expect(held.reload.date).to eq(Date.current - 1)
        expect(today.reload.date).to eq(Date.current)
      end
    end

    it "clears a leftover regeneration claim, so a stranded job cannot adopt the set" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1, regenerating_since: Time.current - 2.days)
        pause_on(Date.current - 1)

        user.resume_generation!

        expect(held.reload.regenerating_since).to be_nil
      end
    end

    it "clears regenerated_at, since the set now belongs to a new day" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1, regenerated_at: Time.current - 1.day)
        pause_on(Date.current - 1)

        user.resume_generation!

        expect(held.reload.regenerated_at).to be_nil
      end
    end

    [ ActiveRecord::RecordNotUnique.new("duplicate key"),
      :record_invalid ].each do |failure|
      it "keeps the pause cleared when the move loses to #{failure.is_a?(Symbol) ? 'a date validation' : 'the unique index'}" do
        travel_to(wednesday) do
          held = exercise_on(Date.current - 1)
          pause_on(Date.current - 1)
          raised = if failure == :record_invalid
            invalid = DailyExercise.new
            invalid.errors.add(:date, :taken)
            ActiveRecord::RecordInvalid.new(invalid)
          else
            failure
          end
          allow_any_instance_of(DailyExercise).to receive(:update!).and_raise(raised)

          expect(user.resume_generation!).to be_nil

          expect(user.reload.paused_generation_at).to be_nil
          expect(held.reload.date).to eq(Date.current - 1)
        end
      end
    end

    it "still surfaces a validation failure that is not the date collision" do
      travel_to(wednesday) do
        exercise_on(Date.current - 1)
        pause_on(Date.current - 1)
        invalid = DailyExercise.new
        invalid.errors.add(:language, :inclusion)
        allow_any_instance_of(DailyExercise).to receive(:update!)
          .and_raise(ActiveRecord::RecordInvalid.new(invalid))

        expect { user.resume_generation! }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    it "clears a same-day generation error the recovered set makes stale" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1)
        pause_on(Date.current - 1)
        user.update!(last_generation_error_date: Date.current, last_generation_error: "Provider timed out")

        user.resume_generation!

        expect(held.reload.date).to eq(Date.current)
        expect(user.reload.last_generation_error_date).to be_nil
        expect(user.last_generation_error).to be_nil
      end
    end

    it "leaves an error from an earlier day alone" do
      travel_to(wednesday) do
        exercise_on(Date.current - 1)
        pause_on(Date.current - 1)
        user.update!(last_generation_error_date: Date.current - 4, last_generation_error: "Old failure")

        user.resume_generation!

        expect(user.reload.last_generation_error_date).to eq(Date.current - 4)
      end
    end

    it "resolves both today and the pause day in the user's zone, not the caller's" do
      tokyoite = User.create!(email: "tokyo@example.com", time_zone: "Asia/Tokyo")
      tokyoite.update!(paused_generation_at: Time.utc(2026, 7, 21, 23)) # 08:00 on the 22nd in Tokyo
      held = tokyoite.daily_exercises.create!(date: Date.new(2026, 7, 22), generated_at: Time.current,
                                             problem_set: { "code_review" => { "question" => "q" } })

      Time.use_zone("UTC") { travel_to(Time.utc(2026, 7, 22, 20)) { tokyoite.resume_generation! } }

      expect(held.reload.date).to eq(Date.new(2026, 7, 23))
    end

    it "reads the pause day in the user's own zone, not the server's" do
      new_yorker = User.create!(email: "ny@example.com", time_zone: "America/New_York")
      # 22:00 on the 21st in New York, which is already the 22nd in UTC.
      new_yorker.update!(paused_generation_at: Time.utc(2026, 7, 22, 2))
      held = new_yorker.daily_exercises.create!(date: Date.new(2026, 7, 21), generated_at: Time.current,
                                               problem_set: { "code_review" => { "question" => "q" } })

      Time.use_zone(new_yorker.effective_time_zone) do
        travel_to(Time.utc(2026, 7, 22, 16)) { new_yorker.resume_generation! }
      end

      expect(held.reload.date).to eq(Date.new(2026, 7, 22))
    end

    it "no-ops on a second call, so a double-tapped Resume moves nothing twice" do
      travel_to(wednesday) do
        held = exercise_on(Date.current - 1)
        pause_on(Date.current - 1)

        expect(user.resume_generation!).to eq(held)
        expect(user.resume_generation!).to be_nil
        expect(held.reload.date).to eq(Date.current)
        expect(user.daily_exercises.count).to eq(1)
      end
    end

    it "is a no-op for a user who was never paused" do
      travel_to(wednesday) do
        untouched = exercise_on(Date.current - 1)

        expect(user.resume_generation!).to be_nil
        expect(untouched.reload.date).to eq(Date.current - 1)
      end
    end

    context "the signals the move exists to correct" do
      it "moves delivered history without making a held draft into adaptation evidence" do
        travel_to(wednesday) do
          held = exercise_on(Date.current - 1)
          user.daily_responses.create!(daily_exercise: held, date: held.date, answers: { "code_review" => "x" },
                                       section_ratings: { "code_review" => "too_hard" })
          pause_on(Date.current - 1)

          expect(user.recent_exercise_history(limit: 20).size).to eq(1)
          expect(CompetencyGate::Evidence.new(user).to_a).to be_empty

          user.resume_generation!

          expect(user.recent_exercise_history(limit: 20)).to be_empty
          expect(CompetencyGate::Evidence.new(user, before: Date.tomorrow).to_a).to be_empty
        end
      end

      it "stops the held set breaking the streak" do
        travel_to(wednesday) do
          user.daily_responses.create!(daily_exercise: exercise_on(Date.current - 2),
                                       date: Date.current - 2, submitted_at: Time.current, answers: {})
          exercise_on(Date.current - 1)
          pause_on(Date.current - 1)

          expect(user.current_streak).to eq(0)

          user.resume_generation!

          expect(user.current_streak).to eq(1)
        end
      end
    end
  end

  describe ".active" do
    it "excludes anonymized users and includes normal ones" do
      normal = create_user(email: "normal@example.com")
      deleted = create_user(email: "deleted@example.com")
      deleted.anonymize!

      expect(User.active).to include(normal)
      expect(User.active).not_to include(deleted)
    end
  end

  describe "exposure index query budget" do
    def count_queries
      count = 0
      sub = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        count += 1 unless payload[:name].to_s =~ /SCHEMA|TRANSACTION/ || payload[:sql] =~ /^\s*(BEGIN|COMMIT|ROLLBACK)/
      end
      yield
      count
    ensure
      ActiveSupport::Notifications.unsubscribe(sub)
    end

    it "renders improved_code visibility for many responses with a single index query shared through inverse_of" do
      user = User.create!(email: "budget@example.com")
      3.times do |i|
        ex = user.daily_exercises.create!(date: Date.current - i, generated_at: Time.current, language: "ruby_rails",
          problem_set: { "code_review" => { "concept" => "n_plus_one" } })
        user.daily_responses.create!(daily_exercise: ex, date: Date.current - i, submitted_at: Time.current,
          answers: { "code_review" => "x" * 20 }, concept_tags: { "code_review" => "n_plus_one" })
      end

      reloaded  = User.find(user.id)
      responses = reloaded.daily_responses.includes(:daily_exercise).to_a

      queries = count_queries { responses.each { |r| r.improved_code_visible?("code_review") } }
      expect(queries).to eq(1)
    end
  end

  describe "#current_streak" do
    include ActiveSupport::Testing::TimeHelpers

    let(:user) { create_user }

    let(:wednesday) { Time.utc(2026, 7, 22, 12) }

    def exercise_on(date)
      user.daily_exercises.create!(date: date, generated_at: Time.current,
                                   problem_set: { "code_review" => { "question" => "q" } })
    end

    def submit_on(date)
      user.daily_responses.create!(daily_exercise: exercise_on(date), date: date,
                                   submitted_at: Time.current, answers: {})
    end

    it "is 0 with no submissions" do
      travel_to(wednesday) { expect(user.current_streak).to eq(0) }
    end

    it "counts consecutive submitted weekdays ending today" do
      travel_to(wednesday) do
        submit_on(Date.current)
        submit_on(Date.current - 1)
        submit_on(Date.current - 2)
        expect(user.current_streak).to eq(3)
      end
    end

    it "bridges weekends: Friday to Monday is continuous" do
      travel_to(wednesday) do
        submit_on(Date.current)
        submit_on(Date.current - 1)
        submit_on(Date.current - 2)
        submit_on(Date.current - 5)
        expect(user.current_streak).to eq(4)
      end
    end

    it "resets at a weekday whose exercise went unsubmitted" do
      travel_to(wednesday) do
        submit_on(Date.current)
        exercise_on(Date.current - 1)
        submit_on(Date.current - 2)
        expect(user.current_streak).to eq(1)
      end
    end

    it "does not break on today while it is still unsubmitted" do
      travel_to(wednesday) do
        exercise_on(Date.current)
        submit_on(Date.current - 1)
        submit_on(Date.current - 2)
        expect(user.current_streak).to eq(2)
      end
    end

    it "skips a weekday where no exercise existed at all" do
      travel_to(wednesday) do
        submit_on(Date.current)
        submit_on(Date.current - 2)
        expect(user.current_streak).to eq(2)
      end
    end

    it "gives no credit for weekend submissions (streak counts weekdays only)" do
      travel_to(wednesday) do
        submit_on(Date.current - 3)
        expect(user.current_streak).to eq(0)
      end
    end

    it "computes 'today' in the caller's zone" do
      # 02:30 UTC Wednesday is Tuesday evening in Los Angeles, so the streak ends on local Tuesday.
      travel_to(Time.utc(2026, 7, 22, 2, 30)) do
        Time.use_zone("America/Los_Angeles") do
          submit_on(Date.current)
          submit_on(Date.current - 1)
          expect(user.current_streak).to eq(2)
        end
      end
    end
  end

  describe "#daily_section_count" do
    let(:user) { User.create!(email: "sections@example.com") }

    it "defaults to Automatic" do
      expect(user.daily_section_count).to be_nil
    end

    it "accepts every count a day can hold" do
      (DailyKinds::FEWEST..ExerciseSection::MAX_SECTIONS).each do |count|
        expect(user.update(daily_section_count: count)).to be(true)
      end
    end

    it "derives its choices from the fewest daily places a set can hold and the largest day" do
      expect(User::DAILY_SECTION_COUNTS).to eq(DailyKinds::FEWEST..ExerciseSection::MAX_SECTIONS)
    end

    it "refuses a count below one section or above the largest day" do
      [ DailyKinds::FEWEST - 1, ExerciseSection::MAX_SECTIONS + 1 ].each do |count|
        user.daily_section_count = count

        expect(user).not_to be_valid
        expect(user.errors[:daily_section_count]).to be_present
      end
    end

    it "refuses a value that would cast to a count or to Automatic" do
      [ "2.5", "abc" ].each do |raw|
        user.daily_section_count = raw

        expect(user).not_to be_valid
      end
    end

    it "does not block an unrelated save when a stored count falls outside today's range" do
      user.update_column(:daily_section_count, ExerciseSection::MAX_SECTIONS + 1)

      expect(user.reload.update(time_zone: "Asia/Tokyo")).to be(true)
    end

    it "never offers fewer sections than the daily kinds every day holds" do
      expect(CompetencyGate::FLOOR).to eq(DailyKinds::COUNT)
    end

    it "no longer reads the retired adaptive_set_size column" do
      expect(User.column_names).not_to include("adaptive_set_size")
    end
  end

  describe "reminder level" do
    let(:user) do
      User.create!(email: "level@example.com", provider: "anthropic", api_keys: { "anthropic" => "sk-ant-test" })
    end

    it "defaults to none, so a new account is not enrolled" do
      expect(user.reminders_none?).to be(true)
      expect(user.push_reminders_enabled?).to be(false)
    end

    it "treats every non-none level as enrolled, since that predicate answers transport" do
      user.update!(reminder_level: :ready)
      expect(user.push_reminders_enabled?).to be(true)

      user.update!(reminder_level: :ready_and_nudges)
      expect(user.push_reminders_enabled?).to be(true)
    end

    it "drops to none when the account is anonymized" do
      user.update!(reminder_level: :ready_and_nudges)
      user.anonymize!
      expect(user.reload.reminders_none?).to be(true)
    end
  end

  describe "section kind preferences" do
    it "starts with no stated preference at all" do
      user = create_user_with_key

      expect(user.section_kind_weights).to eq({})
      expect(user.excluded_section_kinds).to eq([])
    end

    it "accepts a stated stop for a rotatable kind" do
      user = create_user_with_key
      user.section_kind_weights = { "challenge" => 0.25 }

      expect(user).to be_valid
    end

    it "rejects a weight for a kind that does not compete for a slot" do
      user = create_user_with_key
      user.section_kind_weights = { "code_review" => 0.5 }

      expect(user).not_to be_valid
      expect(user.errors[:section_kind_weights]).to be_present
    end

    it "rejects a weight that is not one of the stops" do
      user = create_user_with_key
      user.section_kind_weights = { "challenge" => 3.0 }

      expect(user).not_to be_valid
      expect(user.errors[:section_kind_weights]).to be_present
    end

    it "rejects an exclusion naming an unknown kind" do
      user = create_user_with_key
      user.excluded_section_kinds = [ "nonsense" ]

      expect(user).not_to be_valid
      expect(user.errors[:excluded_section_kinds]).to be_present
    end

    it "allows excluding all but one kind in a slot" do
      user = create_user_with_key
      user.excluded_section_kinds = ExerciseSection.thirds.drop(1).map(&:key)

      expect(user).to be_valid
    end

    it "still saves unrelated attributes when a stored kind has left the registry, so login keeps working" do
      user = create_user_with_key
      user.update!(excluded_section_kinds: [ "parsons_problem" ])

      allow(ExerciseSection).to receive(:rotatable)
        .and_return(ExerciseSection.rotatable(daily: DailyKinds::DEFAULT) - [ ExerciseSection::ParsonsProblem ])

      expect { user.generate_login_code! }.not_to raise_error
    end

    it "still validates a kind the user is actively changing" do
      user = create_user_with_key

      allow(ExerciseSection).to receive(:rotatable)
        .and_return(ExerciseSection.rotatable(daily: DailyKinds::DEFAULT) - [ ExerciseSection::ParsonsProblem ])
      user.excluded_section_kinds = [ "parsons_problem" ]

      expect(user).not_to be_valid
    end

    it "refuses an exclusion that would empty a slot" do
      user = create_user_with_key
      user.excluded_section_kinds = ExerciseSection.thirds.map(&:key)

      expect(user).not_to be_valid
      expect(user.errors[:excluded_section_kinds].join).to include("third")
    end

    it "refuses an exclusion that would empty the fourth slot" do
      user = create_user_with_key
      user.excluded_section_kinds = ExerciseSection.fourths.map(&:key)

      expect(user).not_to be_valid
      expect(user.errors[:excluded_section_kinds].join).to include("fourth")
    end

    describe "difficulty targets" do
      it "starts with no stated target or lock" do
        user = create_user_with_key

        expect(user.section_kind_levels).to eq({})
        expect(user.locked_section_kinds).to eq([])
      end

      it "accepts a level for a kind that does not rotate" do
        user = create_user_with_key
        user.section_kind_levels = { "code_review" => "principal_engineer" }

        expect(user).to be_valid
      end

      it "rejects a level for an unknown kind" do
        user = create_user_with_key
        user.section_kind_levels = { "nonsense" => "senior" }

        expect(user).not_to be_valid
        expect(user.errors[:section_kind_levels]).to be_present
      end

      it "rejects a level outside the vocabulary" do
        user = create_user_with_key
        user.section_kind_levels = { "challenge" => "strong" }

        expect(user).not_to be_valid
        expect(user.errors[:section_kind_levels]).to be_present
      end

      it "rejects a lock naming an unknown kind" do
        user = create_user_with_key
        user.section_kind_levels = { "challenge" => "senior" }
        user.locked_section_kinds = [ "nonsense" ]

        expect(user).not_to be_valid
        expect(user.errors[:locked_section_kinds]).to be_present
      end

      it "rejects a lock with no level" do
        user = create_user_with_key
        user.locked_section_kinds = [ "challenge" ]

        expect(user).not_to be_valid
        expect(user.errors[:locked_section_kinds].join).to include("challenge")
      end

      it "rejects clearing a level that a lock still depends on" do
        user = create_user_with_key
        user.update!(section_kind_levels: { "challenge" => "senior" }, locked_section_kinds: [ "challenge" ])

        user.section_kind_levels = {}

        expect(user).not_to be_valid
        expect(user.errors[:locked_section_kinds]).to be_present
      end

      it "bumps the preferences version when a level or lock changes" do
        user = create_user_with_key

        expect { user.update!(section_kind_levels: { "pattern" => "junior" }) }
          .to change { user.reload.section_kind_preferences_version }.by(1)
        expect { user.update!(locked_section_kinds: [ "pattern" ]) }
          .to change { user.reload.section_kind_preferences_version }.by(1)
      end

      it "leaves the preferences version alone on an unrelated save or a preference assigned its stored value" do
        user = create_user_with_key
        user.update!(section_kind_levels: { "pattern" => "junior" })

        expect { user.generate_login_code! }.not_to(change { user.reload.section_kind_preferences_version })
        expect { user.update!(time_zone: "Asia/Tokyo") }.not_to(change { user.reload.section_kind_preferences_version })
        expect { user.update!(section_kind_levels: { "pattern" => "junior" }, excluded_section_kinds: []) }
          .not_to(change { user.reload.section_kind_preferences_version })
      end

      it "still saves unrelated attributes when a stored level names a retired kind" do
        user = create_user_with_key
        user.update_columns(section_kind_levels: { "retired_kind" => "senior" })

        expect { user.generate_login_code! }.not_to raise_error
      end
    end
  end
end

RSpec.describe User, "#concepts_needing_reinforcement with drills", type: :model do
  let(:user) { User.create!(email: "drill-reinf@example.com") }

  def submit_response(concept:, section: "code_review", self_rating: "too_hard", ai_rating: "developing", date:)
    exercise = user.daily_exercises.create!(date: date, generated_at: Time.current, language: "ruby_rails",
      problem_set: { section => { "concept" => concept } })
    user.daily_responses.create!(daily_exercise: exercise, date: date, submitted_at: Time.current,
      answers: { section => "x" * 20 }, section_ratings: { section => self_rating },
      concept_tags: { section => concept }, ai_review: { section => { "rating" => ai_rating } })
  end

  it "leads with drilled concepts, flagged, ahead of history-derived entries" do
    submit_response(concept: "n_plus_one", date: Date.current)
    ConceptDrills.start!(user, concept: "memoization", bucket: "ruby_rails")

    expect(user.concepts_needing_reinforcement).to eq([
      { concept: "memoization", bucket: "ruby_rails", tier: "standard", drilled: true },
      { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard" }
    ])
  end

  it "lists a concept that is both drilled and in history once, in the drilled position with its tier" do
    submit_response(concept: "n_plus_one", date: Date.current)
    submit_response(concept: "memoization", date: Date.current - 1)
    ConceptDrills.start!(user, concept: "memoization", bucket: "ruby_rails")
    user.concept_masteries.find_by(concept: "memoization").update!(tier: :reduced)

    result = user.concepts_needing_reinforcement
    expect(result.first).to eq(concept: "memoization", bucket: "ruby_rails", tier: "reduced", drilled: true)
    expect(result.count { |h| h[:concept] == "memoization" }).to eq(1)
  end

  it "orders drilled concepts never-seen first, then least recently seen" do
    submit_response(concept: "n_plus_one", date: Date.current - 1)
    submit_response(concept: "memoization", date: Date.current - 5)
    ConceptDrills.start!(user, concept: "n_plus_one", bucket: "ruby_rails")
    ConceptDrills.start_group!(user, group: "module_design", bucket: "ruby_rails")
    user.concept_masteries.create!(concept: "memoization", language: "ruby_rails", drilled_at: Time.current)

    drilled = user.concepts_needing_reinforcement.select { |h| h[:drilled] }.map { |h| h[:concept] }
    expect(drilled.last(2)).to eq(%w[memoization n_plus_one])
    expect(drilled.first(3)).to match_array(ConceptVocabulary::MODULE_DESIGN_CONCEPTS)
  end

  it "holds a drilled concept back while it is paused" do
    ConceptDrills.start!(user, concept: "n_plus_one", bucket: "ruby_rails")
    user.concept_masteries.find_by(concept: "n_plus_one").update!(tier: :paused, cooldown_remaining: 2)

    expect(user.concepts_needing_reinforcement).to eq([])
  end

  it "with hostable:, offers only drills the caller says today can host" do
    ConceptDrills.start!(user, concept: "sync_vs_async", bucket: "architecture")
    ConceptDrills.start!(user, concept: "n_plus_one", bucket: "ruby_rails")

    only_rails = ->(_concept, bucket) { bucket == "ruby_rails" }
    expect(user.concepts_needing_reinforcement(hostable: only_rails).map { |h| h[:concept] }).to eq(%w[n_plus_one])
    expect(user.concepts_needing_reinforcement(hostable: ->(*) { true }).map { |h| h[:concept] })
      .to match_array(%w[n_plus_one sync_vs_async])
  end

  it "with hostable:, offers only history entries the caller says today can host" do
    exercise = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
                                     problem_set: { "code_review" => { "concept" => "n_plus_one" } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current - 1, submitted_at: Time.current,
                          answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => "too_hard" },
                          concept_tags: { "code_review" => "n_plus_one" }, ai_review: { "code_review" => { "rating" => "developing" } })

    expect(user.concepts_needing_reinforcement(hostable: ->(*) { false })).to eq([])
    expect(user.concepts_needing_reinforcement(hostable: ->(*) { true }).map { |h| h[:concept] }).to eq(%w[n_plus_one])
  end

  it "applies the bucket filters to drilled concepts" do
    ConceptDrills.start!(user, concept: "scope_creep", bucket: "plan_review")
    ConceptDrills.start!(user, concept: "n_plus_one", bucket: "ruby_rails")

    expect(user.concepts_needing_reinforcement(bucket: "plan_review").map { |h| h[:concept] }).to eq(%w[scope_creep])
    expect(user.concepts_needing_reinforcement(exclude_buckets: %w[plan_review]).map { |h| h[:concept] }).to eq(%w[n_plus_one])
  end
end

RSpec.describe User, "#concepts_needing_reinforcement across language buckets", type: :model do
  let(:user) { User.create!(email: "mixed-reinf@example.com", language: "mixed") }

  def submit_response(concept:, language:, date:, self_rating: "too_hard", ai_rating: "developing")
    exercise = user.daily_exercises.create!(date: date, generated_at: Time.current, language: language,
      problem_set: { "code_review" => { "concept" => concept } })
    user.daily_responses.create!(daily_exercise: exercise, date: date, submitted_at: Time.current,
      answers: { "code_review" => "x" * 20 }, section_ratings: { "code_review" => self_rating },
      concept_tags: { "code_review" => concept }, ai_review: { "code_review" => { "rating" => ai_rating } })
  end

  it "carries each entry's bucket and keeps a same-named concept from both languages" do
    submit_response(concept: "over_mocking", language: "javascript", date: Date.current)
    submit_response(concept: "over_mocking", language: "ruby_rails", date: Date.current - 1)

    expect(user.concepts_needing_reinforcement).to eq([
      { concept: "over_mocking", bucket: "javascript", tier: "standard" },
      { concept: "over_mocking", bucket: "ruby_rails", tier: "standard" }
    ])
  end

  it "resolves mastery per bucket, so a mastered javascript occurrence does not hide a struggling ruby one" do
    submit_response(concept: "over_mocking", language: "javascript", date: Date.current,
                    self_rating: "right_level", ai_rating: "strong")
    submit_response(concept: "over_mocking", language: "ruby_rails", date: Date.current - 1)

    expect(user.concepts_needing_reinforcement).to eq([ { concept: "over_mocking", bucket: "ruby_rails", tier: "standard" } ])
  end
end

RSpec.describe User, "#recent_performance without feedback", type: :model do
  it "carries no feedback key, so nothing free-form reaches the generation prompt" do
    user = User.create!(email: "no-feedback@example.com")
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                            problem_set: { "code_review" => { "concept" => "n_plus_one" } })
    user.daily_responses.create!(daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                                 ai_review: { "code_review" => { "rating" => "solid" } },
                                 answers: { "code_review" => "x" * 20 }, concept_tags: { "code_review" => "n_plus_one" })

    expect(user.recent_performance.first).not_to have_key(:feedback)
    expect(DailyResponse.column_names).not_to include("feedback_text")
  end
end

RSpec.describe User, "#carry_held_set_forward!", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:wednesday) { Time.utc(2026, 7, 22, 12) }
  let(:user) { User.create!(email: "holder@example.com", time_zone: "UTC") }

  def pause_on(date)
    user.update!(paused_generation_at: date.in_time_zone(user.effective_time_zone) + 9.hours)
  end

  def exercise_on(date)
    user.daily_exercises.create!(date: date, generated_at: Time.current,
                                 problem_set: { "code_review" => { "question" => "q" } })
  end

  it "re-dates the unfinished set and its draft to today while the pause stays in place" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      draft = user.daily_responses.create!(daily_exercise: held, date: Date.current - 1,
                                           answers: { "code_review" => "a partial answer here" })
      pause_on(Date.current - 1)

      expect(user.carry_held_set_forward!).to eq(held)
      expect(held.reload.date).to eq(Date.current)
      expect(draft.reload.date).to eq(Date.current)
      expect(user.reload.paused_generation_at).to be_present
    end
  end

  it "moves the plan notes with the set, so the coverage cap and the dashboard lines follow it" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      held.update!(plan_notes: { "coverage" => "plan_review", "shared_concept" => "feature_envy" })
      pause_on(Date.current - 1)

      user.carry_held_set_forward!

      expect(user.daily_exercises.for_date.first.plan_notes)
        .to eq("coverage" => "plan_review", "shared_concept" => "feature_envy")
    end
  end

  it "does nothing for a user who is not paused" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)

      expect(user.carry_held_set_forward!).to be_nil
      expect(held.reload.date).to eq(Date.current - 1)
    end
  end

  it "leaves a submitted set where it is, so nothing new is offered while paused" do
    travel_to(wednesday) do
      done = exercise_on(Date.current - 1)
      user.daily_responses.create!(daily_exercise: done, date: Date.current - 1, submitted_at: Time.current, answers: {})
      pause_on(Date.current - 1)

      expect(user.carry_held_set_forward!).to be_nil
      expect(done.reload.date).to eq(Date.current - 1)
    end
  end

  it "leaves a set alone whose response was submitted after it was read as held" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      response = user.daily_responses.create!(daily_exercise: held, date: Date.current - 1,
                                              answers: { "code_review" => "a" * 20 }, submitted_at: Time.current)
      pause_on(Date.current - 1)
      allow(user).to receive(:held_exercise).and_return(held)

      expect(user.carry_held_set_forward!).to be_nil
      expect(held.reload.date).to eq(Date.current - 1)
      expect(response.reload.date).to eq(Date.current - 1)
    end
  end

  it "writes the exercise before its response" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      user.daily_responses.create!(daily_exercise: held, date: Date.current - 1, answers: { "code_review" => "draft" })
      pause_on(Date.current - 1)

      updates = []
      subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        sql = payload[:sql]
        updates << "daily_exercises" if sql.start_with?("UPDATE \"daily_exercises\"")
        updates << "daily_responses" if sql.start_with?("UPDATE \"daily_responses\"")
      end
      user.carry_held_set_forward!
      ActiveSupport::Notifications.unsubscribe(subscription)

      expect(updates.first(2)).to eq(%w[daily_exercises daily_responses])
    end
  end

  it "leaves a held set that fails validation in place instead of raising" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      held.update_columns(language: "klingon")
      pause_on(Date.current - 1)

      expect { expect(user.carry_held_set_forward!).to be_nil }.not_to raise_error
      expect(held.reload.date).to eq(Date.current - 1)
    end
  end

  it "never moves a set over one already dated today" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      today = exercise_on(Date.current)
      pause_on(Date.current - 1)

      expect(user.carry_held_set_forward!).to be_nil
      expect(held.reload.date).to eq(Date.current - 1)
      expect(today.reload.date).to eq(Date.current)
    end
  end

  it "moves the held set only when it is the one named by only:" do
    travel_to(wednesday) do
      held = exercise_on(Date.current - 1)
      stray = exercise_on(Date.current - 3)
      pause_on(Date.current - 1)

      expect(user.carry_held_set_forward!(only: stray.id)).to be_nil
      expect(held.reload.date).to eq(Date.current - 1)
      expect(user.carry_held_set_forward!(only: held.id)).to eq(held)
      expect(held.reload.date).to eq(Date.current)
    end
  end
end

RSpec.describe User, "#current_exercise!", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:wednesday) { Time.utc(2026, 7, 22, 12) }
  let(:user) { User.create!(email: "current@example.com", time_zone: "UTC") }

  around { |example| travel_to(wednesday) { example.run } }

  def exercise_on(date)
    user.daily_exercises.create!(date: date, generated_at: Time.current, problem_set: { "code_review" => { "question" => "q" } })
  end

  def hold(date)
    exercise_on(date).tap { user.update!(paused_generation_at: date.in_time_zone("UTC") + 9.hours) }
  end

  it "matches #todays_exercise, which reads only the set dated today" do
    hold(Date.current - 1)
    expect(user.todays_exercise).to be_nil

    today = exercise_on(Date.current)
    expect(user.todays_exercise).to eq(today)
  end

  it "returns today's set without moving anything" do
    held = hold(Date.current - 1)
    today = exercise_on(Date.current)

    expect(user.current_exercise!(carry: true)).to eq(today)
    expect(held.reload.date).to eq(Date.current - 1)
  end

  it "carries the held set and its draft forward and returns it when told to" do
    held = hold(Date.current - 1)
    draft = user.daily_responses.create!(daily_exercise: held, date: Date.current - 1, answers: { "code_review" => "wip" })

    expect(user.current_exercise!(carry: true)).to eq(held)
    expect(held.reload.date).to eq(Date.current)
    expect(draft.reload.date).to eq(Date.current)
  end

  it "is today's date lookup with no move when told not to carry" do
    held = hold(Date.current - 1)

    expect(user.current_exercise!(carry: false)).to be_nil
    expect(held.reload.date).to eq(Date.current - 1)
  end

  it "returns nil when nothing is held and the last set was submitted on its own day" do
    finished = exercise_on(Date.current - 1)
    user.daily_responses.create!(daily_exercise: finished, date: finished.date, answers: { "code_review" => "a" * 20 },
                                 submitted_at: 1.day.ago)

    expect(user.current_exercise!(carry: true)).to be_nil
  end

  it "returns a running account's unsubmitted earlier set without moving it, whether or not told to carry" do
    open_set = exercise_on(Date.current - 1)

    expect(user.current_exercise!(carry: false)).to eq(open_set)
    expect(user.current_exercise!(carry: true)).to eq(open_set)
    expect(open_set.reload.date).to eq(Date.current - 1)
  end

  it "keeps evidence dates true: never moves a set whose response was submitted after the held read" do
    held = hold(Date.current - 1)
    response = user.daily_responses.create!(daily_exercise: held, date: Date.current - 1, answers: { "code_review" => "wip" })
    allow(held).to receive(:with_response_locked).and_wrap_original do |original, &work|
      response.update_columns(submitted_at: Time.current)
      original.call(&work)
    end
    allow(user).to receive(:held_exercise).and_return(held)

    expect(user.current_exercise!(carry: true)).to be_nil
    expect(held.reload.date).to eq(Date.current - 1)
    expect(response.reload.date).to eq(Date.current - 1)
  end
end

RSpec.describe User, "#recent_exercise_history with dropped sections", type: :model do
  it "counts a dropped section as scheduled for rotation and carries its count" do
    user = User.create!(email: "drops@example.com")
    user.daily_exercises.create!(date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => { "question" => "q" }, "pattern" => { "question" => "q" } },
      dropped_sections: [ "challenge" ])

    entry = user.recent_exercise_history(limit: 5).first

    expect(entry.section_keys).to match_array(%w[code_review pattern challenge])
    expect(entry.delivered_section_keys).to match_array(%w[code_review pattern])
    expect(entry.dropped).to eq(1)
  end
end

RSpec.describe User, "trials", type: :model do
  it "is ready with its own key or an active trial, and nothing else" do
    bare = User.create!(email: "bare@example.com")
    expect(bare).not_to be_provider_ready
    expect(create_user_with_key).to be_provider_ready

    trial = create_trial_user(provider: "fake")
    expect(trial).to be_provider_ready
    expect(trial).to be_trial
    travel_to(trial.trial_ends_at + 1.second) do
      expect(trial).not_to be_provider_ready
      expect(trial).to be_trial_ended
    end
  end

  it "reads a trial account that stored a key of its own as an own-key account, ended or not" do
    trial = create_trial_user(provider: "fake")
    expect(trial).to be_on_trial
    expect(trial).to be_trial_active(now: trial.trial_ends_at - 1.second)
    expect(trial).not_to be_trial_active(now: trial.trial_ends_at)

    trial.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-own" })
    expect(trial).not_to be_on_trial
    expect(trial).not_to be_trial_ended
    expect(trial).to be_provider_ready
    travel_to(trial.trial_ends_at + 1.second) do
      expect(trial).to be_trial
      expect(trial).not_to be_trial_ended
      expect(trial).to be_provider_ready
    end
  end

  it "ends the trial when the account is deleted" do
    trial = create_trial_user(provider: "fake")
    trial.anonymize!

    expect(trial.reload).not_to be_trial_active
    expect(trial).not_to be_provider_ready
    expect { AiService.for(trial) }.to raise_error(ProviderError::TrialEndedError)
  end

  it "ends the trial at the end of its last day in the user's zone, on the chosen provider" do
    invite, = mint_trial_code(days: 3)
    stub_env("HOUSE_FAKE_API_KEY" => "fake-house-key")
    user = User.create!(email: "z@example.com", time_zone: "Asia/Tokyo")

    expect(user.start_trial!(invite: invite, provider: "fake", consented_at: Time.utc(2026, 10, 6, 14),
                             now: Time.utc(2026, 10, 6, 14))).to be(true)

    expect(user.provider).to eq("fake")
    expect(user.trial_started_at).to eq(Time.utc(2026, 10, 6, 14))
    expect(user.trial_ends_at.in_time_zone("Asia/Tokyo").strftime("%F %T")).to eq("2026-10-08 23:59:59")
  end

  it "counts the trial from when the seat is taken after Tokyo midnight, keeping consent before it as its own time" do
    invite, = mint_trial_code(days: 3)
    stub_env("HOUSE_FAKE_API_KEY" => "fake-house-key")
    user = User.create!(email: "z@example.com", time_zone: "Asia/Tokyo")
    consented = Time.utc(2026, 10, 6, 14, 55)
    redeemed  = Time.utc(2026, 10, 6, 15, 5)

    expect(user.start_trial!(invite: invite, provider: "fake", consented_at: consented, now: redeemed)).to be(true)

    expect(user).to have_attributes(trial_consented_at: consented, trial_started_at: redeemed)
    expect(user.trial_ends_at.in_time_zone("Asia/Tokyo").strftime("%F %T")).to eq("2026-10-09 23:59:59")
  end

  it "refuses a trial on a provider with no house key, a missing code, or a second trial, taking no seat" do
    invite, = mint_trial_code(seats: 3)
    user = User.create!(email: "z@example.com")

    expect(user.start_trial!(invite: invite, provider: "openai", consented_at: Time.current)).to be(false)
    expect(user.start_trial!(invite: nil, provider: "fake", consented_at: Time.current)).to be(false)
    expect(invite.reload.redeemed_count).to eq(0)

    stub_env("HOUSE_FAKE_API_KEY" => "fake-house-key")
    expect(user.start_trial!(invite: invite, provider: "fake", consented_at: Time.current)).to be(true)
    expect(user.start_trial!(invite: invite, provider: "fake", consented_at: Time.current)).to be(false)
    expect(invite.reload.redeemed_count).to eq(1)
  end

  it "keeps a provider with no stored key valid for a trial account" do
    trial = create_trial_user(provider: "fake")
    expect(trial.api_keys).to be_nil
    expect(trial).to be_valid
  end
end

RSpec.describe User, "generation status", type: :model do
  let(:user) { User.create!(email: "status@example.com") }

  it "records a failure, then a message, then clears them, even when the stored provider and language are invalid" do
    user.update_columns(provider: "nonsense", language: "cobol")

    user.record_generation_failure!(SetupError.new("User has no recognized AI provider configured"))
    expect(user.reload).to have_attributes(last_generation_failure: "setup", last_generation_error_date: Date.current)

    user.record_generation_message!("every section failed its check")
    expect(user.reload).to have_attributes(last_generation_error: "every section failed its check", last_generation_failure: nil)

    user.clear_generation_failure!
    expect(user.reload).to have_attributes(last_generation_error_date: nil, last_generation_error: nil)
  end

  it "touches updated_at when it writes" do
    user.update_columns(updated_at: 1.day.ago)

    expect { user.record_generation_message!("x") }.to change { user.reload.updated_at }
  end
end
