# spec/models/daily_exercise_spec.rb
require "rails_helper"

RSpec.describe DailyExercise, type: :model do
  let(:user) { User.create!(email: "exercise-owner@example.com") }

  describe "#active_section_keys" do
    let(:exercise) do
      described_class.new(user: user, date: Date.current, generated_at: Time.current,
        problem_set: { "code_review" => {}, "design_comparison" => {}, "architecture" => {}, "challenge" => {} })
    end

    it "keeps the historical slot resolution when the manifest is absent" do
      expect(exercise.active_section_keys).to eq(%w[code_review design_comparison architecture])
    end

    it "uses the persisted order and only the manifest keys" do
      exercise.update!(section_order: %w[challenge code_review])

      expect(exercise.reload.active_section_keys).to eq(%w[challenge code_review])
    end

    it "raises when a projection leaves out a column the model knows about" do
      exercise.save!
      exercise.update!(section_order: %w[challenge])
      projected = described_class.select(:id, :problem_set, :plan_notes).find(exercise.id)

      expect { projected.active_section_keys }.to raise_error(ActiveModel::MissingAttributeError, /section_order/)
    end

    [ [], {}, [ "unknown" ], [ "pattern" ], %w[code_review code_review] ].each do |order|
      it "rejects an invalid manifest of #{order.inspect}" do
        exercise.section_order = order

        expect(exercise).not_to be_valid
        expect(exercise.errors[:section_order]).to be_present
      end
    end
  end

  it "defaults language to ruby_rails" do
    exercise = DailyExercise.create!(user: user, date: Date.current,
                                     problem_set: { "code_review" => {} }, generated_at: Time.current)
    expect(exercise.language).to eq("ruby_rails")
  end

  it "rejects an unrecognized language" do
    exercise = DailyExercise.new(user: user, date: Date.current,
                                 problem_set: { "code_review" => {} }, generated_at: Time.current,
                                 language: "python")
    expect(exercise).not_to be_valid
    expect(exercise.errors[:language]).to be_present
  end

  it "rejects 'mixed' -- language must be a resolved, generatable language, never the meta-preference" do
    exercise = DailyExercise.new(user: user, date: Date.current,
                                 problem_set: { "code_review" => {} }, generated_at: Time.current,
                                 language: "mixed")
    expect(exercise).not_to be_valid
    expect(exercise.errors[:language]).to be_present
  end

  it "accepts ruby_rails and javascript" do
    expect(DailyExercise.new(user: user, date: Date.current, problem_set: { "code_review" => {} },
                             generated_at: Time.current, language: "ruby_rails")).to be_valid
    expect(DailyExercise.new(user: user, date: Date.current, problem_set: { "code_review" => {} },
                             generated_at: Time.current, language: "javascript")).to be_valid
  end

  describe "#regeneration_offered?" do
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, problem_set: { "code_review" => {} }, generated_at: Time.current)
    end

    it "offers a fresh set until the response is reviewed or the day has already regenerated" do
      expect(exercise.regeneration_offered?(nil)).to be(true)
      expect(exercise.regeneration_offered?(DailyResponse.new(user: user, daily_exercise: exercise))).to be(true)

      reviewed = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
                                       ai_review: { "code_review" => { "rating" => "solid" } })
      expect(exercise.regeneration_offered?(reviewed)).to be(false)

      exercise.update!(regenerated_at: Time.current)
      expect(exercise.regeneration_offered?(nil)).to be(false)
    end

    it "never offers one for a set dated before today, which regeneration cannot replace" do
      exercise.update!(date: Date.current - 1)

      expect(exercise.regeneration_offered?(nil)).to be(false)
    end
  end

  describe "#concepts_withheld_before_submission" do
    def exercise_with(code_review)
      DailyExercise.new(user: user, date: Date.current, problem_set: {
                          "code_review" => code_review, "design_comparison" => { "concept" => "god_object" } })
    end

    it "lists the concept of a section whose kind hides it until submission" do
      expect(exercise_with({ "concept" => "memoization", "purpose" => "Sum the prices." }).concepts_withheld_before_submission)
        .to eq(%w[memoization])
    end

    it "lists nothing on a day whose sections all show their concept, or for an untagged section" do
      expect(exercise_with({ "concept" => "memoization" }).concepts_withheld_before_submission).to eq([])
      expect(exercise_with({ "concept" => "other", "purpose" => "Sum the prices." }).concepts_withheld_before_submission).to eq([])
    end
  end

  describe "#visible_section" do
    def exercise_with(architecture)
      DailyExercise.new(user: user, date: Date.current, section_order: %w[architecture], problem_set: { "architecture" => architecture })
    end

    let(:architecture) do
      { "question" => "Which store?", "options" => [ "Postgres", "Redis" ],
        "reference" => { "tagline" => "Pick the store the constraints favour.", "tradeoffs" => [ "Speed", "Durability" ] } }
    end

    it "leaves a Guided Architecture section's reference out, so the duck never reads it before submission" do
      shown = exercise_with(architecture.merge("support_mode" => "guided")).visible_section("architecture")

      expect(shown).not_to include("reference")
      expect(shown).to include("question" => "Which store?", "options" => [ "Postgres", "Redis" ])
    end

    it "keeps an Independent Architecture section's reference, as before" do
      shown = exercise_with(architecture.merge("support_mode" => "independent")).visible_section("architecture")

      expect(shown).to include("reference" => architecture["reference"])
    end
  end

  describe "#visible_section for a Guided Code Review section" do
    let(:stored) do
      ProblemSetIngest.call({ "code_review" => FakeService::CodeReview::GUIDED.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
        daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "junior" }, support_modes: { "code_review" => "guided" })
        .problem_set.fetch("code_review")
    end
    let(:exercise) do
      described_class.create!(user: user, date: Date.current, generated_at: Time.current, section_order: %w[code_review],
                              problem_set: { "code_review" => stored })
    end

    def save_answer(parts)
      response = exercise.daily_response || user.daily_responses.create!(daily_exercise: exercise, date: exercise.date)
      response.update!(answers: { "code_review" => StructuredAnswer.encode(parts, stored) })
    end

    def shown = described_class.find(exercise.id).visible_section("code_review")

    it "holds steps 2 and 3, and their options, back from the duck until step 1 has a saved answer" do
      option = stored["parts"][1]["options"].first["text"]

      expect(shown["parts"].map { |part| part["id"] }).to eq(%w[part_1 synthesis])
      expect(SectionContext.render(shown)).not_to include(option)

      save_answer("part_2" => "a")
      expect(shown["parts"].map { |part| part["id"] }).to eq(%w[part_1 synthesis])

      save_answer("part_1" => "The sum call inside the loop.")
      expect(shown["parts"].map { |part| part["id"] }).to eq(%w[part_1 part_2 part_3 synthesis])
      expect(SectionContext.render(shown)).to include(option)
      expect(shown).not_to have_key("answer_key")
    end

    it "shows every step of a Guided section of a kind that doesn't hold steps back" do
      expect(ExerciseSection::Pattern.guided_steps.reveal_after_first).to be(false)
      pattern = { "parts" => stored["parts"], "support_mode" => "guided" }

      expect(ExerciseSection::Pattern.visible(pattern, answer: nil)["parts"]).to eq(stored["parts"])
    end
  end

  describe "#concept_pairs" do
    def exercise_with(code_review)
      DailyExercise.new(user: user, date: Date.current, language: "ruby_rails", problem_set: {
                          "code_review" => code_review, "design_comparison" => { "concept" => "god_object" },
                          "plan_review" => { "concept" => "other" } })
    end

    it "pairs each tagged section's concept with its bucket, skipping untagged sections" do
      expect(exercise_with({ "concept" => "memoization" }).concept_pairs)
        .to contain_exactly([ "memoization", "ruby_rails" ], [ "god_object", ConceptBucket.for("design_comparison", "ruby_rails") ])
    end

    it "leaves out a concept withheld until submission when asked for what a fresh set may show" do
      exercise = exercise_with({ "concept" => "memoization", "purpose" => "Sum the prices." })

      expect(exercise.concept_pairs.map(&:first)).to include("memoization")
      expect(exercise.concept_pairs(before_submission: true).map(&:first)).to eq(%w[god_object])
    end
  end

  describe "#active_section_keys" do
    it "returns the four sections a current exercise presents" do
      exercise = DailyExercise.new(problem_set: {
        "code_review" => {}, "pattern" => {}, "architecture" => {}, "plan_review" => {}
      })
      expect(exercise.active_section_keys).to eq(%w[code_review pattern architecture plan_review])
    end

    it "presents both fixed kinds first on a day that holds them" do
      exercise = DailyExercise.new(problem_set: {
        "design_comparison" => {}, "code_review" => {}, "challenge" => {}, "plan_review" => {}
      })
      expect(exercise.active_section_keys).to eq(%w[code_review design_comparison challenge plan_review])
    end

    it "returns three for an exercise generated before the fourth slot existed" do
      exercise = DailyExercise.new(problem_set: { "code_review" => {}, "pattern" => {}, "challenge" => {} })
      expect(exercise.active_section_keys).to eq(%w[code_review pattern challenge])
    end

    # FakeService answers with every kind, and a real provider can return an extra third or fourth.
    it "counts only the precedence-resolved third and fourth when a payload holds several" do
      exercise = DailyExercise.new(problem_set: {
        "code_review"     => {}, "pattern"        => {},
        "architecture"    => {}, "challenge"      => {}, "security_review" => {}, "parsons_problem" => {},
        "plan_review"     => {}, "ambiguity_hunt" => {}
      })
      expect(exercise.active_section_keys).to eq(%w[code_review pattern architecture plan_review])
    end

    it "skips a third or fourth key holding null or a non-Hash value, falling through to the next real one" do
      exercise = DailyExercise.new(problem_set: {
        "code_review" => {}, "pattern" => {}, "architecture" => nil, "security_review" => "not a section",
        "challenge" => {}, "plan_review" => [], "ambiguity_hunt" => {}
      })
      expect(exercise.active_section_keys).to eq(%w[code_review pattern challenge ambiguity_hunt])
    end

    it "resolves parsons_problem when it is the only third-shaped key present" do
      exercise = DailyExercise.new(problem_set: { "code_review" => {}, "pattern" => {}, "parsons_problem" => {} })
      expect(exercise.active_section_keys).to eq(%w[code_review pattern parsons_problem])
    end

    it "drops a fixed key holding a non-Hash value" do
      exercise = DailyExercise.new(problem_set: { "code_review" => "junk", "pattern" => {}, "challenge" => {} })
      expect(exercise.active_section_keys).to eq(%w[pattern challenge])
    end

    it "reads the same keys ExerciseSection.resolved_keys does for FakeService's every-kind set" do
      exercise = DailyExercise.new(problem_set: FakeService::EXERCISE_PROBLEM_SET)

      expect(exercise.active_section_keys).to eq(ExerciseSection.resolved_keys(FakeService::EXERCISE_PROBLEM_SET, daily: DailyKinds::DEFAULT))
      expect(exercise.active_section_keys).to eq(%w[code_review design_comparison pattern architecture])
    end
  end

  describe "#active_section_keys for a row planned with another pair" do
    let(:pair_user) do
      User.create!(email: "pair-row@example.com", daily_section_kinds: %w[architecture code_review])
    end

    it "keeps the planned pair and its rotated third, in order, after a reload and after the user's pair changes" do
      set = %w[architecture code_review challenge].index_with { { "question" => "?" } }
      exercise = DailyExercise.create!(user: pair_user, date: Date.current, generated_at: Time.current,
        problem_set: set, section_order: nil,
        plan_notes: { "daily_kinds" => %w[architecture code_review], "size" => 3, "size_reason" => "gate" })

      expect(exercise.reload.active_section_keys).to eq(%w[architecture code_review challenge])

      pair_user.update!(daily_section_kinds: [])

      expect(DailyExercise.find(exercise.id).active_section_keys).to eq(%w[architecture code_review challenge])
    end

    it "reads a row with no recorded pair with the default pair, which shows only one of two thirds" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "architecture" => {}, "code_review" => {}, "challenge" => {} })

      expect(exercise.active_section_keys).to eq(%w[code_review architecture])
    end
  end

  describe "section presence" do
    it "agrees with active_section_keys about what counts as present" do
      problem_set = {
        "code_review" => { "question" => "q" },
        "pattern"     => "not a section",
        "challenge"   => { "question" => "q" }
      }
      exercise = DailyExercise.new(problem_set: problem_set)

      present = problem_set.keys.select { |key| ExerciseSection.present?(problem_set, key) }

      expect(exercise.active_section_keys).to match_array(present)
    end
  end

  describe "#start_over!" do
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
        problem_set: { "code_review" => { "question" => "q" } },
        plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    end
    let!(:draft) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: { "code_review" => "draft" }) }

    it "keeps the legacy scope for Hash notes with no reset revision" do
      expect(Rails.logger).not_to receive(:warn)
      expect(exercise.reload.draft_scope).to eq("#{exercise.id}-#{exercise.generated_at.strftime("%s%6N")}")
    end

    [ [], nil ].each do |notes|
      context "with persisted #{notes.inspect} plan notes" do
        before do
          DuckThread.append!(exercise, "code_review", message: "why?", answer: "what runs first?",
                            expected_version: 0, expected_scope: exercise.draft_scope)
          if notes.nil?
            DailyExercise.where(id: exercise.id).update_all("plan_notes = 'null'::jsonb")
          else
            exercise.update!(plan_notes: notes)
          end
          exercise.reload
        end

        it "reads the legacy scope with a content-free warning without changing notes" do
          expect(Rails.logger).to receive(:warn).with("[draft_scope] exercise_id=#{exercise.id} invalid=plan_notes fallback=revision_zero")
          expect(exercise.draft_scope).to eq("#{exercise.id}-#{exercise.generated_at.strftime("%s%6N")}")
          expect(exercise.reload.plan_notes).to eq(notes)
        end

        it "rejects reset before touching the duck or response and preserves stored metadata" do
          original = exercise.attributes
          duck = DuckThread.find_by!(daily_exercise: exercise)
          threads = duck.attributes
          expect(DuckThread).not_to receive(:start_over!)

          expect { exercise.start_over!(response_id: draft.id) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
            expect(error.record.errors).to be_added(:plan_notes, :invalid)
          }

          expect(draft.reload.answers).to eq("code_review" => "draft")
          expect(duck.reload.attributes).to eq(threads)
          expect(exercise.reload.attributes).to eq(original)
        end
      end
    end

    it "invalidates each reset without changing generation, opening or planning facts" do
      original = exercise.attributes.except("updated_at", "plan_notes")
      notes = exercise.plan_notes
      scope = exercise.draft_scope
      expect(exercise.start_over!(response_id: draft.id)).to eq(:cleared)
      expect(exercise.reload.draft_scope).not_to eq(scope)
      expect(exercise.attributes.except("updated_at", "plan_notes")).to eq(original)
      expect(exercise.plan_notes).to include(notes)
      expect(exercise.freshness_against(scope)).to eq(:stale)
      expect(exercise.freshness_against(exercise.draft_scope)).to eq(:current)

      second = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date)
      second_scope = exercise.draft_scope
      exercise.start_over!(response_id: second.id)
      expect([ scope, second_scope, exercise.reload.draft_scope ].uniq.size).to eq(3)
    end

    it "keeps offline identity through duck writes, ordinary saves and opening the set" do
      scope, token = exercise.draft_scope, draft.draft_token
      DuckThread.append!(exercise, "code_review", message: "why?", answer: "what runs first?",
                        expected_version: 0, expected_scope: scope)
      DuckThread.clear!(exercise, "code_review", expected_scope: scope)
      exercise.mark_opened!
      expect(exercise.reload.draft_scope).to eq(scope)
      expect(draft.reload.draft_token).to eq(token)
      draft.update!(answers: { "code_review" => "An ordinary autosave." })
      expect(exercise.reload.draft_scope).to eq(scope)
    end

    it "does not let an old reset delete the response that replaced its target" do
      old_id = draft.id
      exercise.start_over!(response_id: old_id)
      fresh = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: { "code_review" => "fresh" })
      scope = exercise.draft_scope

      expect(exercise.start_over!(response_id: old_id)).to eq(:stale)
      expect(fresh.reload.answers).to eq("code_review" => "fresh")
      expect(exercise.reload.draft_scope).to eq(scope)
    end

    it "rolls back the emptied thread and deleted response if advancing scope fails" do
      scope = exercise.draft_scope
      DuckThread.append!(exercise, "code_review", message: "why?", answer: "what runs first?",
                        expected_version: 0, expected_scope: scope)
      allow(exercise).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(exercise))

      expect { exercise.start_over!(response_id: draft.id) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(draft.reload.answers).to eq("code_review" => "draft")
      expect(exercise.reload.draft_scope).to eq(scope)
      expect(DuckThread.for(exercise).user_turn_count("code_review")).to eq(1)
    end

    it "still recognizes a regeneration after a reset as a replaced set" do
      exercise.start_over!(response_id: draft.id)
      scope = exercise.draft_scope
      exercise.update!(generated_at: exercise.generated_at + 1.second, plan_notes: {})

      expect(exercise.freshness_against(scope)).to eq(:replaced)
    end
  end

  describe "#with_response_locked" do
    let(:user) { User.create!(email: "locked-#{SecureRandom.hex(3)}@example.com") }
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                            problem_set: { "code_review" => { "question" => "q" } })
    end

    it "yields nil when the day has no response" do
      expect { |block| exercise.with_response_locked(&block) }.to yield_with_args(nil)
    end

    it "yields the response as committed, not as a copy loaded earlier" do
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {})
      exercise.daily_response
      DailyResponse.where(daily_exercise_id: exercise.id).update_all(submitted_at: Time.current)

      exercise.with_response_locked { |response| expect(response).to be_submitted }
    end

    it "yields nil when the response was deleted after the exercise loaded it" do
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {})
      exercise.daily_response
      DailyResponse.where(daily_exercise_id: exercise.id).delete_all

      expect { |block| exercise.with_response_locked(&block) }.to yield_with_args(nil)
    end

    it "locks the exercise before the response" do
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {})
      locked_tables = []
      record = ->(*, payload) { locked_tables << payload[:sql][/FROM "(\w+)"/, 1] if payload[:sql].include?("FOR UPDATE") }

      ActiveSupport::Notifications.subscribed(record, "sql.active_record") { exercise.with_response_locked { } }

      expect(locked_tables).to eq(%w[daily_exercises daily_responses])
    end

    it "returns the block's value" do
      expect(exercise.with_response_locked { :done }).to eq(:done)
    end
  end

  describe ".set_id_from_scope" do
    it "reads the set id from a draft scope, with or without a revision" do
      expect(DailyExercise.set_id_from_scope("42-1700000000123456")).to eq("42")
      expect(DailyExercise.set_id_from_scope("42-1700000000123456-r3")).to eq("42")
    end

    it "matches the id in a set's own scope" do
      set = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                  problem_set: { "code_review" => { "question" => "q" } })

      expect(DailyExercise.set_id_from_scope(set.draft_scope)).to eq(set.id.to_s)
    end

    it "is nil for a blank or malformed scope" do
      [ nil, "", "42", "abc-123", "42-123-x" ].each do |scope|
        expect(DailyExercise.set_id_from_scope(scope)).to be_nil
      end
    end
  end

  describe "#freshness_against" do
    let(:user) { User.create!(email: "fresh-model@example.com") }
    let(:set) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                            problem_set: { "code_review" => { "question" => "q" } })
    end

    def written_again(exercise)
      exercise.draft_scope.tap { exercise.update!(generated_at: exercise.generated_at + 1.second) }
    end

    it "is current for this set's own scope" do
      expect(set.freshness_against(set.draft_scope)).to eq(:current)
    end

    it "is replaced for an earlier write of this row" do
      shown = written_again(set)

      expect(set.freshness_against(shown)).to eq(:replaced)
    end

    it "is stale, not replaced, for a later write than the one stored" do
      later = "#{set.id}-#{set.generated_at.strftime('%s%6N').to_i + 1}"

      expect(set.freshness_against(later)).to eq(:stale)
    end

    it "is stale for another row's scope" do
      expect(set.freshness_against("#{set.id + 1}-1")).to eq(:stale)
      expect(set.freshness_against("#{set.id}0-1")).to eq(:stale)
    end

    it "is stale for no scope" do
      expect(set.freshness_against(nil)).to eq(:stale)
      expect(set.freshness_against("")).to eq(:stale)
    end

    it "is stale, never replaced, for anything that is not a draft scope" do
      [ "garbage", "#{set.id}", "#{set.id}-", "#{set.id}-abc", "#{set.id}-1-1", " #{set.id}-1", "#{set.id}-1\n",
        "-1", "<script>", [ "#{set.id}-1" ], { "id" => set.id } ].each do |shown|
        expect(set.freshness_against(shown)).to eq(:stale), "expected #{shown.inspect} to be stale"
      end
    end

    it "is current while the set is regenerating, whatever scope is shown" do
      shown = set.draft_scope
      set.update!(regenerating_since: 10.seconds.ago)

      expect(set.freshness_against(shown)).to eq(:current)
      expect(set.freshness_against("1-1")).to eq(:current)
      expect(set.freshness_against(nil)).to eq(:current)
      expect(set.freshness_against("#{set.id}-1")).to eq(:current)
    end

    it "is replaced only once the rewrite has finished" do
      shown = set.draft_scope
      set.update!(regenerating_since: Time.current)

      expect(set.freshness_against(shown)).to eq(:current)

      set.update!(generated_at: set.generated_at + 1.second, regenerating_since: nil)

      expect(set.freshness_against(shown)).to eq(:replaced)
    end

    it "keeps the rewrite test private, since it is right only after the regenerating check" do
      expect(set).not_to respond_to(:rewritten_since?)
      expect(set.respond_to?(:rewritten_since?, true)).to be(true)
    end
  end

  describe "#regenerating?" do
    let(:user) { User.create!(email: "regen-model@example.com") }

    def exercise(regenerating_since: nil)
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                            problem_set: { "code_review" => { "question" => "q" } },
                            regenerating_since: regenerating_since)
    end

    it "is false when no regeneration has been claimed" do
      expect(exercise).not_to be_regenerating
    end

    it "is true while a fresh claim is held" do
      expect(exercise(regenerating_since: 10.seconds.ago)).to be_regenerating
    end

    # A dead worker would otherwise strand the user on a spinner forever.
    it "is false once the claim is older than the stale window" do
      stale = DailyExercise::REGENERATION_STALE_AFTER.ago - 1.second
      expect(exercise(regenerating_since: stale)).not_to be_regenerating
    end

    # A shorter claim lets a still-running job look abandoned, so a second one piles on.
    it "outlasts the worker's generation budget" do
      expect(DailyExercise::REGENERATION_STALE_AFTER.to_i).to be > CallProfiles::GENERATION_READ_TIMEOUT
    end

    it "outlasts the draft call's worst case, retries included, plus job pickup" do
      worst_case = CallProfiles.worst_case_call_seconds(CallProfiles::GENERATION_READ_TIMEOUT)

      expect(DailyExercise::REGENERATION_STALE_AFTER.to_i)
        .to be >= worst_case + DailyExercise::JOB_PICKUP_MARGIN.to_i
    end

    it "outlasts the regeneration deadline by the write margin, so the write after the last call keeps its claim" do
      expect(DailyExercise::WRITE_MARGIN).to be_positive
      expect(DailyExercise::REGENERATION_STALE_AFTER)
        .to eq(DailyExercise::REGENERATION_DEADLINE + DailyExercise::WRITE_MARGIN)
    end

    it "sets the deadline to one worst-case draft and judge, plus pickup" do
      first_pass = CallProfiles.worst_case_seconds_for("generate_exercise") + CallProfiles.worst_case_seconds_for("judge_section")

      expect(DailyExercise::REGENERATION_DEADLINE.to_i).to eq(first_pass + DailyExercise::JOB_PICKUP_MARGIN.to_i)
    end
    it "still holds a claim taken seven minutes ago, past the old six-minute window" do
      held = exercise(regenerating_since: 7.minutes.ago)

      expect(held).to be_regenerating
      expect(held.claim_regenerating!(regenerated_at: nil)).to be_nil
    end
  end

  describe ".acknowledge_unopened!" do
    let(:today) { Date.new(2026, 11, 12) }
    let(:resumed_at) { Time.utc(2026, 11, 12, 15) }
    let(:written) { Time.utc(2026, 11, 1, 13) }

    def set_on(date, owner: user, **columns)
      DailyExercise.create!(user: owner, date: date, problem_set: { "code_review" => {} }, generated_at: written,
                            created_at: written, updated_at: written, **columns)
    end

    def with_response(set)
      DailyResponse.create!(user: set.user, daily_exercise: set, date: set.date, answers: {})
      set
    end

    it "stamps every set of the user that counts as unopened, and says how many" do
      old = [ today - 9, today - 2, today - 1 ].map { |date| set_on(date) }

      expect(user.daily_exercises.acknowledge_unopened!(today: today, at: resumed_at)).to eq(3)

      expect(old.map { |set| set.reload.opened_at }).to eq([ resumed_at ] * 3)
    end

    it "leaves today's set, a set with a response row, a set already opened and another user's sets as they are" do
      opened = Time.utc(2026, 11, 10, 9)
      todays = set_on(today)
      saved = with_response(set_on(today - 1))
      seen = set_on(today - 2, opened_at: opened)
      theirs = set_on(today - 1, owner: User.create!(email: "other-owner@example.com"))

      expect(user.daily_exercises.acknowledge_unopened!(today: today, at: resumed_at)).to eq(0)

      expect([ todays, saved, seen, theirs ].map { |set| set.reload.opened_at }).to eq([ nil, nil, opened, nil ])
    end

    it "writes one statement and leaves updated_at alone" do
      sets = [ today - 2, today - 1 ].map { |date| set_on(date) }
      queries = []
      counting = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:sql].match?(/SAVEPOINT/) }

      ActiveSupport::Notifications.subscribed(counting, "sql.active_record") do
        user.daily_exercises.acknowledge_unopened!(today: today, at: resumed_at)
      end

      expect(queries.size).to eq(1)
      expect(sets.map { |set| set.reload.updated_at }).to eq([ written, written ])
    end

    it "stamps exactly the sets UnopenedSets calls unopened, so the stamp and the pause decision cannot drift apart" do
      sets = [ set_on(today), set_on(today - 1), with_response(set_on(today - 2)), set_on(today - 3, opened_at: written),
               with_response(set_on(today - 4, opened_at: written)), set_on(today - 5) ]
      counted = user.daily_exercises.latest_openings(sets.size).select { |entry| UnopenedSets.unopened?(entry, today: today) }

      user.daily_exercises.acknowledge_unopened!(today: today, at: resumed_at)

      stamped = sets.select { |set| set.reload.opened_at == resumed_at }
      expect(stamped.map(&:date)).to match_array(counted.map(&:date))
      expect(stamped.map(&:date)).to contain_exactly(today - 1, today - 5)
    end
  end

  describe "#mark_opened!" do
    let(:generated) { Time.utc(2026, 11, 10, 13) }
    let(:set) do
      DailyExercise.create!(user: user, date: Date.new(2026, 11, 10), problem_set: { "code_review" => {} },
                            generated_at: generated, created_at: generated, updated_at: generated)
    end

    it "starts a new set unopened" do
      expect(set.opened_at).to be_nil
    end

    it "stamps the set once and leaves updated_at alone" do
      first = Time.utc(2026, 11, 10, 15)
      travel_to(first) { set.mark_opened! }
      travel_to(first + 2.hours) { set.mark_opened! }

      expect(set.opened_at).to eq(first)
      expect(set.reload).to have_attributes(opened_at: first, updated_at: generated)
    end

    it "keeps the time another request stamped first, though this copy was loaded before it" do
      stale = DailyExercise.find(set.id)
      first = Time.utc(2026, 11, 10, 15)
      travel_to(first) { set.mark_opened! }

      travel_to(first + 1.minute) { stale.mark_opened! }

      expect(set.reload.opened_at).to eq(first)
    end

    it "writes with one statement and reads nothing back" do
      set
      queries = []
      counting = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:sql].match?(/SAVEPOINT/) }

      ActiveSupport::Notifications.subscribed(counting, "sql.active_record") { 2.times { set.mark_opened! } }

      expect(queries.size).to eq(1)
      expect(queries.first).to match(/\AUPDATE "daily_exercises" SET "opened_at"/)
    end

    it "runs no callback and no validation" do
      set.problem_set = nil

      expect { set.mark_opened! }.not_to raise_error
      expect(DailyExercise.find(set.id).opened_at).to be_present
    end
  end
end

RSpec.describe DailyExercise, type: :model do
  describe ".freshness_against" do
    it "names an out-of-date page only when it names a set and no current set exists" do
      expect(described_class.freshness_against(current: nil, scope: "1-123")).to eq(:out_of_date)
      [ nil, "", " " ].each do |scope|
        expect(described_class.freshness_against(current: nil, scope: scope)).to eq(:current)
      end
    end

    it "keeps the existing set freshness answer" do
      current = instance_double(described_class)
      %i[current stale replaced].each do |outcome|
        expect(current).to receive(:freshness_against).with("1-123").and_return(outcome)
        expect(described_class.freshness_against(current: current, scope: "1-123")).to eq(outcome)
      end
    end
  end
end
