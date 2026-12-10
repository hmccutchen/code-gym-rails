require "rails_helper"

RSpec.describe DailyResponse, type: :model do
  describe "#mastery_tag" do
    let(:exercise) { DailyExercise.new(language: "ruby_rails", problem_set: { "code_review" => {}, "architecture" => {} }) }
    let(:response) do
      described_class.new(daily_exercise: exercise,
        concept_tags: { "code_review" => "n_plus_one", "architecture" => "sync_vs_async" })
    end

    it "returns strict bucket identities without selecting submitted, answered or assessed evidence" do
      expect(response.mastery_tag("code_review")).to eq(%w[ruby_rails n_plus_one])
      expect(response.mastery_tag("architecture")).to eq(%w[architecture sync_vs_async])
    end

    it "rejects excluded kinds and off-vocabulary or non-concept tags" do
      exercise.problem_set["code_review"]["purpose"] = "Find a trap"
      expect(response.mastery_tag("code_review")).to be_nil
      exercise.problem_set["code_review"].delete("purpose")
      [ "retired_concept", "sync_vs_async", "other", nil ].each do |concept|
        response.concept_tags["code_review"] = concept
        expect(response.mastery_tag("code_review")).to be_nil
      end
      response.concept_tags = []
      expect(response.mastery_tag("code_review")).to be_nil
    end
  end

  describe "assessment evidence" do
    let(:exercise) do
      DailyExercise.new(problem_set: { "code_review" => { "question" => "q" }, "pattern" => { "question" => "q" } })
    end
    let(:response) do
      described_class.new(daily_exercise: exercise, submitted_at: Time.current,
                          answers: { "code_review" => "x", "pattern" => "y" },
                          ai_review: { "code_review" => { "rating" => "strong" } })
    end

    it "uses valid partial answers immediately, without inventing completion" do
      expect(response.assessed_sections).to eq([ "code_review" ])
      expect(response.completion_evidence?).to be(false)
      response.ai_review["pattern"] = { "rating" => "developing" }
      expect(response.assessed_sections).to eq(%w[code_review pattern])
      expect(response.completion_evidence?).to be(true)
    end

    it "does not wait for a skipped walkthrough, or count an empty submitted day" do
      response.answers["pattern"] = ""
      expect(response.completion_evidence?).to be(true)
      expect(response.fully_reviewed?).to be(false)
      response.answers = {}
      expect(response.assessed_sections).to be_empty
      expect(response.completion_evidence?).to be(false)
    end

    it "rejects drafts and inactive or off-list grades" do
      response.submitted_at = nil
      expect(response.assessed_sections).to be_empty
      response.submitted_at = Time.current
      response.ai_review = { "code_review" => { "rating" => "excellent" }, "challenge" => { "rating" => "strong" } }
      response.answers["challenge"] = "x"
      expect(response.assessed_sections).to be_empty
    end

    it "treats malformed structural containers as absent evidence" do
      [ nil, [], "bad", 1 ].each do |bad|
        %i[answers ai_review].each do |attribute|
          original = response.public_send(attribute)
          response.public_send("#{attribute}=", bad)
          expect(response.assessed_sections).to be_empty
          expect(response.completion_evidence?).to be(false)
          response.public_send("#{attribute}=", original)
        end
        %i[problem_set plan_notes].each do |attribute|
          original = exercise.public_send(attribute)
          exercise.public_send("#{attribute}=", bad)
          expect(response.assessed_sections).to be_empty
          exercise.public_send("#{attribute}=", original)
        end
      end
    end

    it "ignores malformed review sections and self-ratings without requiring optional metadata" do
      [ nil, [], "bad", 1 ].each do |bad|
        response.ai_review = { "code_review" => bad }
        response.section_ratings = bad
        expect(response.ai_rating_for("code_review")).to be_nil
        expect(response.self_rating_for("code_review")).to be_nil
        expect(response.assessed_sections).to be_empty
      end
      response.ai_review = { "code_review" => { "rating" => "strong" } }
      response.section_ratings = { "code_review" => "injected instruction" }
      expect(response.self_rating_for("code_review")).to be_nil
      expect(response.assessed_sections).to eq([ "code_review" ])
    end
  end

  it "refuses a second response for the same exercise, whatever its date" do
    user = User.create!(email: "one-response@example.com")
    exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                     problem_set: { "code_review" => { "question" => "q" } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {})

    expect { DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.yesterday, answers: {}) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  describe "#practice_started?" do
    let(:response) { described_class.new(answers: {}, section_ratings: {}) }

    it "is false for a fresh response" do
      expect(response.practice_started?).to be(false)
      response.answers = { "code_review" => "  ", "pattern" => nil }
      expect(response.practice_started?).to be(false)
    end

    it "is true once the response is submitted, holds an answer or holds a rating" do
      expect(described_class.new(answers: {}, section_ratings: {}, submitted_at: Time.current).practice_started?).to be(true)
      expect(described_class.new(answers: { "code_review" => "x" }, section_ratings: {}).practice_started?).to be(true)
      expect(described_class.new(answers: {}, section_ratings: { "code_review" => "right_level" }).practice_started?).to be(true)
    end
  end

  describe "#review_provider_key" do
    let(:user) { User.create!(email: "label@example.com", provider: "openai", api_keys: { "openai" => "sk-proj-x" }) }

    it "is the provider that wrote the review" do
      expect(DailyResponse.new(user: user, review_provider: "anthropic").review_provider_key).to eq("anthropic")
    end

    it "falls back to the user's provider for a review written before it was recorded" do
      expect(DailyResponse.new(user: user, review_provider: nil).review_provider_key).to eq("openai")
    end
  end

  describe ".answered_kinds_for" do
    let(:user) { User.create!(email: "kinds@example.com") }

    def response_on(date, ratings, submitted: true)
      exercise = DailyExercise.create!(user: user, date: date, generated_at: Time.current, language: "ruby_rails",
                                       problem_set: { "code_review" => { "question" => "q" } })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: date, section_ratings: ratings,
                            submitted_at: (Time.current if submitted))
    end

    it "collects the rated kinds of submitted responses only" do
      response_on(Date.current - 2, { "code_review" => "right_level", "pattern" => "too_hard" })
      response_on(Date.current - 1, { "challenge" => "too_easy" }, submitted: false)

      expect(DailyResponse.answered_kinds_for(user)).to eq(Set["code_review", "pattern"])
    end

    it "leaves out a skipped section, which a submitted response carries no rating for" do
      response_on(Date.current - 1, { "code_review" => "right_level" })

      expect(DailyResponse.answered_kinds_for(user)).not_to include("pattern")
    end

    it "ignores another user's answers" do
      other = User.create!(email: "kinds-other@example.com")
      exercise = DailyExercise.create!(user: other, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                       problem_set: { "code_review" => { "question" => "q" } })
      DailyResponse.create!(user: other, daily_exercise: exercise, date: Date.current,
                            section_ratings: { "code_review" => "right_level" }, submitted_at: Time.current)

      expect(DailyResponse.answered_kinds_for(user)).to be_empty
    end

    it "skips a stored value that is not a map" do
      response_on(Date.current - 1, {}).update_column(:section_ratings, [ "code_review" ])

      expect(DailyResponse.answered_kinds_for(user)).to be_empty
    end
  end

  describe "pseudocode rounds" do
    def response_for(rounds)
      user     = User.create!(email: "pseudo-#{SecureRandom.hex(4)}@example.com")
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       language: "ruby_rails",
                                       problem_set: { "pseudocode_to_code" => { "question" => "Plan it" } })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            pseudocode_rounds: rounds)
    end

    it "defaults to an empty hash and reads a missing section as empty" do
      response = response_for({})

      expect(response.pseudocode_rounds).to eq({})
      expect(response.pseudocode_round("pseudocode_to_code")).to eq({})
      expect(response.critiqued?("pseudocode_to_code")).to be(false)
      expect(response.translated?("pseudocode_to_code")).to be(false)
    end

    # [].present? is false, so a list-based guard would stop capping the common "no gaps found" case.
    it "counts a critique that found nothing as spent" do
      response = response_for("pseudocode_to_code" => {
        "gaps_found" => false, "critique" => [], "critiqued_at" => Time.current.iso8601
      })

      expect(response.critiqued?("pseudocode_to_code")).to be(true)
      expect(response.translated?("pseudocode_to_code")).to be(false)
    end

    it "reports a translation once code has been stored" do
      response = response_for("pseudocode_to_code" => {
        "generated_code" => "def f; end", "translated_at" => Time.current.iso8601
      })

      expect(response.translated?("pseudocode_to_code")).to be(true)
      expect(response.critiqued?("pseudocode_to_code")).to be(false)
    end

    describe "the critique claim" do
      let(:section) { "pseudocode_to_code" }
      let(:response) { response_for({}) }

      def claim(scope = response.daily_exercise.reload.draft_scope)
        response.claim_pseudocode_critique!(section, shown_scope: scope)
      end

      def record(token)
        response.record_pseudocode_critique!(section, token, pseudocode: "sort then walk", gaps_found: false, gaps: [])
      end

      it "returns a token, then refuses a second claim while the first is fresh" do
        token, refusal = claim

        expect(token).to be_present
        expect(refusal).to be_nil
        expect(response.reload.pseudocode_round(section)["critique_claimed_at"]).to eq(token)
        expect(claim).to eq([ nil, :check_running ])
      end

      it "refuses a claim once the round has been critiqued" do
        record(claim.first)

        expect(claim).to eq([ nil, :already_checked ])
      end

      it "refuses a page scope the exercise no longer has, and writes no claim" do
        expect(claim("#{response.daily_exercise_id}-1")).to eq([ nil, :stale ])
        expect(response.reload.pseudocode_round(section)).not_to have_key("critique_claimed_at")
      end

      it "refuses as stale once start over has deleted the response" do
        scope = response.daily_exercise.draft_scope
        DailyResponse.where(id: response.id).delete_all

        expect(claim(scope)).to eq([ nil, :stale ])
      end

      it "records the critique and releases the claim with the token that took it" do
        token, = claim

        expect(record(token)).to be(true)
        round = response.reload.pseudocode_round(section)
        expect(round).to include("initial_pseudocode" => "sort then walk", "gaps_found" => false, "critique" => [])
        expect(round).not_to have_key("critique_claimed_at")
        expect(response.critiqued?(section)).to be(true)
      end

      it "lets a stale claim be taken over, and leaves the new claim alone when the old caller writes or releases" do
        stale, = claim
        travel DailyResponse::REVIEW_CLAIM_STALE_AFTER + 1.minute
        fresh, = claim

        expect(fresh).to be_present
        expect(fresh).not_to eq(stale)
        expect(record(stale)).to be(false)
        response.release_pseudocode_critique!(section, stale)

        expect(response.reload.pseudocode_round(section)["critique_claimed_at"]).to eq(fresh)
        expect(response.critiqued?(section)).to be(false)
      end

      it "hands the round back on release with its own token" do
        token, = claim
        response.release_pseudocode_critique!(section, token)

        expect(response.reload.pseudocode_round(section)).not_to have_key("critique_claimed_at")
        expect(claim.first).to be_present
      end
    end
  end

  describe ".review_points" do
    it "strips entries and drops blanks from an array" do
      expect(DailyResponse.review_points([ "  Spotted the N+1  ", "", "Missed the index", nil ]))
        .to eq([ "Spotted the N+1", "Missed the index" ])
    end

    it "wraps a legacy string in a single-item array" do
      expect(DailyResponse.review_points("One dense paragraph covering several points"))
        .to eq([ "One dense paragraph covering several points" ])
    end

    it "returns an empty array for nil, a blank string, and an empty array" do
      expect(DailyResponse.review_points(nil)).to eq([])
      expect(DailyResponse.review_points("   ")).to eq([])
      expect(DailyResponse.review_points([])).to eq([])
    end

    it "tolerates unexpected non-string, non-array shapes as a one-item array" do
      expect(DailyResponse.review_points({ "a" => "b" })).to eq([ { "a" => "b" }.to_s ])
      expect(DailyResponse.review_points(42)).to eq([ "42" ])
    end
  end

  describe ".improved_code_text" do
    it "preserves a code block's leading indentation, unlike .review_points" do
      code = "def foo\n  bar\nend"
      expect(DailyResponse.improved_code_text(code)).to eq(code)
    end

    it "tolerates the Array shape drift review_points guards against, joined without stripping entries" do
      expect(DailyResponse.improved_code_text([ "  def foo", "  bar", "end" ]))
        .to eq("  def foo\n  bar\nend")
    end

    it "treats nil and blank as absent" do
      expect(DailyResponse.improved_code_text(nil)).to be_nil
      expect(DailyResponse.improved_code_text("")).to be_nil
      expect(DailyResponse.improved_code_text("   ")).to be_nil
      expect(DailyResponse.improved_code_text([])).to be_nil
    end
  end

  let(:user) { User.create!(email: "dev@example.com") }

  let(:exercise) do
    user.daily_exercises.create!(
      date: Date.current,
      generated_at: Time.current,
      problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s" },
        "pattern"     => { "title" => "Pat", "question" => "pattern-q" },
        "challenge"   => { "question" => "challenge-q" }
      }
    )
  end

  let(:next_exercise) do
    user.daily_exercises.create!(date: Date.current + 1, generated_at: Time.current, problem_set: exercise.problem_set)
  end

  describe "#draft_token" do
    let(:response) do
      described_class.create!(user: user, daily_exercise: exercise, date: Date.current,
                              answers: { "code_review" => "First answer", "pattern" => "Second answer" },
                              section_ratings: { "code_review" => "right_level" })
    end

    it "names the set, the response and what is saved" do
      expect(response.draft_token).to start_with("#{exercise.draft_scope}:#{response.id}:")
    end

    it "reads the same however the saved answers are ordered" do
      reordered = described_class.new(user: user, daily_exercise: exercise, id: response.id,
                                      answers: response.answers.to_a.reverse.to_h,
                                      section_ratings: response.section_ratings)

      expect(reordered.draft_token).to eq(response.draft_token)
    end

    it "changes when the saved answers or ratings change" do
      token = response.draft_token

      response.update!(answers: response.answers.merge("pattern" => "A newer answer"))
      after_answer = response.draft_token
      response.update!(section_ratings: { "code_review" => "too_hard" })

      expect([ token, after_answer, response.draft_token ].uniq.size).to eq(3)
    end

    it "stays the same when only a pseudocode round is written" do
      token = response.draft_token

      response.merge_pseudocode_round!("pseudocode_to_code", "critique_claimed_at" => Time.current.iso8601)

      expect(response.reload.draft_token).to eq(token)
    end

    it "marks a response that has never been saved" do
      unsaved = described_class.new(user: user, daily_exercise: exercise, date: Date.current)

      expect(unsaved.draft_token).to start_with("#{exercise.draft_scope}:new:")
    end
  end

  describe "#answered_sections" do
    it "returns keys whose answers have any substance, a short one included" do
      daily_response = user.daily_responses.create!(
        daily_exercise: exercise,
        date: Date.current,
        answers: { "code_review" => "Found the N+1 in the loop", "pattern" => "short", "challenge" => "" }
      )

      expect(daily_response.answered_sections).to eq([ "code_review", "pattern" ])
      expect(daily_response.completeness).to eq(67)
    end

    it "computes completeness against the exercise's own section count, not a hardcoded 3" do
      exercise = DailyExercise.create!(user: User.create!(email: "four-section@example.com"),
                                       date: Date.current, generated_at: Time.current,
                                       problem_set: {
                                         "code_review" => {}, "pattern" => {}, "challenge" => {}, "plan_review" => {}
                                       })
      response = DailyResponse.new(daily_exercise: exercise,
                                   answers: { "code_review" => "a" * 20, "pattern" => "", "challenge" => "", "plan_review" => "" })
      expect(response.completeness).to eq(25)
    end

    it "computes completeness against the sections presented, not every payload key" do
      exercise = DailyExercise.create!(user: User.create!(email: "eight-key@example.com"),
                                       date: Date.current, generated_at: Time.current,
                                       problem_set: ExerciseSection.keys.index_with { {} })
      answer = ->(key) { key == "design_comparison" ? ExerciseSection::DesignComparison.encode_answer("a", "a" * 40) : "a" * 20 }
      response = DailyResponse.new(daily_exercise: exercise,
                                   answers: exercise.active_section_keys.index_with(&answer))

      expect(exercise.active_section_keys.size).to eq(ExerciseSection::MAX_SECTIONS)
      expect(response.completeness).to eq(100)
    end

    it "does not count whitespace-only answers, however long" do
      daily_response = user.daily_responses.create!(
        daily_exercise: exercise,
        date: Date.current,
        answers: { "code_review" => " " * 20 }
      )

      expect(daily_response.answered_sections).to be_empty
    end

    context "with a scaffolded section" do
      let(:scaffold) { [ "Which cache, and why:", "How you'd invalidate it:" ] }

      let(:scaffolded_exercise) do
        user.daily_exercises.create!(
          date: Date.current, generated_at: Time.current,
          problem_set: { "architecture" => { "question" => "q", "answer_scaffold" => scaffold } }
        )
      end

      def response_with(answer)
        DailyResponse.new(user: user, daily_exercise: scaffolded_exercise, date: Date.current,
                          answers: { "architecture" => answer })
      end

      def template
        ExerciseSection::Architecture.scaffold_template(scaffolded_exercise.problem_set["architecture"])
      end

      it "does not count a section holding nothing but its scaffold" do
        expect(response_with(template).answered_sections).to be_empty
      end

      it "counts one word typed under the labels, and nothing for the labels with only whitespace added" do
        expect(response_with(template + "  \n").answered_sections).to be_empty
        expect(response_with(template + "Redis").answered_sections).to eq([ "architecture" ])
      end

      it "falls back to the kind's default labels when the problem carries no scaffold" do
        legacy = user.daily_exercises.create!(
          date: Date.current - 1, generated_at: Time.current,
          problem_set: { "architecture" => { "question" => "q" } }
        )
        pristine = ExerciseSection::Architecture::DEFAULT_SCAFFOLD.join("\n\n\n")
        legacy_response = DailyResponse.new(user: user, daily_exercise: legacy, date: legacy.date,
                                            answers: { "architecture" => pristine })

        expect(legacy_response.answered_sections).to be_empty
      end
    end

    it "ignores an answer for a section the exercise no longer presents" do
      daily_response = user.daily_responses.create!(
        daily_exercise: exercise,
        date: Date.current,
        answers: {
          "code_review"  => "Found the N+1 in the loop",
          "pattern"      => "Service objects, because the callback chain hides the order",
          "challenge"    => "Memoize the tier lookup outside the loop",
          "architecture" => "A stale answer from before this day was regenerated"
        }
      )

      expect(daily_response.answered_sections).to eq(%w[code_review pattern challenge])
      expect(daily_response.completeness).to eq(100)
    end

    it "leaves untemplated kinds on the plain length rule" do      daily_response = user.daily_responses.create!(
        daily_exercise: exercise,
        date: Date.current,
        answers: { "code_review" => "Which option, and why:" }
      )

      expect(daily_response.answered_sections).to eq([ "code_review" ])
    end
  end

  describe "#submit_blocker" do
    def draft(answers:, ratings: {})
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current,
                                   answers: answers, section_ratings: ratings)
    end

    it "blocks on having nothing answered, even when every section is rated" do
      response = draft(answers: {}, ratings: {
        "code_review" => "right_level", "pattern" => "right_level", "challenge" => "right_level"
      })

      expect(response.submit_blocker).to eq(:unanswered)
      expect(response).not_to be_submittable
    end

    it "blocks on an answered section that has no rating" do
      response = draft(answers: { "code_review" => "a" * 20 })

      expect(response.submit_blocker).to eq(:unrated)
      expect(response).not_to be_submittable
    end

    it "does not ask for a rating on a section that was skipped" do
      response = draft(answers: { "code_review" => "a" * 20, "pattern" => "", "challenge" => "" },
                       ratings: { "code_review" => "too_hard" })

      expect(response.submit_blocker).to be_nil
      expect(response).to be_submittable
    end

    it "still blocks when one of several answered sections is unrated" do
      response = draft(answers: { "code_review" => "a" * 20, "pattern" => "b" * 20 },
                       ratings: { "code_review" => "right_level" })

      expect(response.submit_blocker).to eq(:unrated)
    end

    it "ignores a rating on an unanswered section when checking an answered one" do
      response = draft(answers: { "code_review" => "a" * 20, "pattern" => "" },
                       ratings: { "pattern" => "too_easy" })

      expect(response.submit_blocker).to eq(:unrated)
    end

    it "is submittable when every section is answered and rated" do
      response = draft(answers: { "code_review" => "a" * 20, "pattern" => "b" * 20, "challenge" => "c" * 20 },
                       ratings: { "code_review" => "too_easy", "pattern" => "right_level", "challenge" => "too_hard" })

      expect(response).to be_submittable
    end
  end

  describe "positional submit gates" do
    [ 1, 2, 3 ].each do |count|
      it "requires an explicit complete #{count}-block order and its rating" do
        exercise = DailyExercise.new(problem_set: {
          "parsons_problem" => { "blocks" => Array.new(count) { |i| "block #{i}" } }
        })
        response = described_class.new(daily_exercise: exercise,
          section_ratings: { "parsons_problem" => "right_level" })
        expect(response.submit_blocker).to eq(:unanswered)
        expect(response).not_to be_submittable

        response.answers = { "parsons_problem" => "order:#{(0...count).to_a.join(',')}" }
        response.section_ratings = {}
        expect(response.submit_blocker).to eq(:unrated)

        response.section_ratings = { "parsons_problem" => "right_level" }
        expect(response).to be_submittable
        response.answers = { "parsons_problem" => "order:0,0,0,0,0,0" }
        expect(response.submit_blocker).to eq(:unanswered)
      end
    end
  end

  describe "#answered_concept_tags" do
    it "keeps only the tags of sections that were answered, a short answer included" do
      response = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current,
        answers: { "code_review" => "a" * 20, "pattern" => "", "challenge" => "short" },
        concept_tags: { "code_review" => "n_plus_one", "pattern" => "memoization", "challenge" => "caching" }
      )

      expect(response.answered_concept_tags).to eq("code_review" => "n_plus_one", "challenge" => "caching")
      expect(response.concept_tags.keys).to contain_exactly("code_review", "pattern", "challenge")
    end
  end

  describe "#answered? on a short answer" do
    it "counts any substantive text, however short, and leaves a blank section unanswered" do
      response = described_class.new(daily_exercise: exercise, answers: { "code_review" => "N+1?", "pattern" => "  " })

      expect(response.answered?("code_review")).to be(true)
      expect(response.answered?("pattern")).to be(false)
      expect(response.answered?("challenge")).to be(false)
    end
  end

  describe "#answer_for" do
    it "uses the answered rule while preserving the original substantive answer" do
      response = described_class.new(daily_exercise: exercise,
        answers: { "code_review" => "add index", "pattern" => "My approach:\nUse a bounded cache" })

      expect(response.answer_for("code_review")).to eq("add index")
      expect(response.answer_for("challenge")).to be_nil
      expect(response.answer_for("pattern")).to eq("My approach:\nUse a bounded cache")
    end

    describe "positional answer completion" do
      [ 1, 2, 3 ].each do |count|
        it "counts an explicit #{count}-block arrangement" do
          exercise = DailyExercise.new(problem_set: { "parsons_problem" => { "blocks" => Array.new(count, "block") } })
          order = "order:#{(0...count).to_a.join(',')}"
          response = described_class.new(daily_exercise: exercise, answers: { "parsons_problem" => order })

          expect(response.answered?("parsons_problem")).to be(true)
          expect(response.answered_sections).to eq([ "parsons_problem" ])
          expect(response.answer_for("parsons_problem")).to eq(order)
        end
      end

      [ nil, "", "order:", "order:0", "order:0,0", "order:-1,9", "order:0,1,2" ].each do |value|
        it "does not count an untouched or incomplete two-block arrangement #{value.inspect}" do
          exercise = DailyExercise.new(problem_set: { "parsons_problem" => { "blocks" => %w[first second] } })
          response = described_class.new(daily_exercise: exercise, answers: { "parsons_problem" => value })
          expect(response.answered?("parsons_problem")).to be(false)
        end
      end
    end

    it "reads legacy rows without a scaffold and preserves valid Parsons orders" do
      response = described_class.new(answers: { "parsons_problem" => "order:2,0,4,1,3" })
      expect(response.answer_for("parsons_problem")).to eq("order:2,0,4,1,3")
    end
  end

  describe ".normalize_answers" do
    let(:scaffold) { [ "Which cache, and why:", "How you'd invalidate it:" ] }

    let(:scaffolded_exercise) do
      user.daily_exercises.create!(
        date: Date.current, generated_at: Time.current,
        problem_set: { "architecture" => { "question" => "q", "answer_scaffold" => scaffold },
                       "code_review"  => { "question" => "q", "snippet" => "s" } }
      )
    end

    def template
      ExerciseSection::Architecture.scaffold_template(scaffolded_exercise.problem_set["architecture"])
    end

    it "blanks a section holding nothing but its scaffold" do
      expect(DailyResponse.normalize_answers({ "architecture" => template }, scaffolded_exercise))
        .to eq("architecture" => "")
    end

    # Browsers submit textarea content with CRLF, so the untouched scaffold arrives in that shape.
    it "blanks an untouched scaffold submitted with browser line endings" do
      submitted = template.gsub("\n", "\r\n")

      expect(DailyResponse.normalize_answers({ "architecture" => submitted }, scaffolded_exercise))
        .to eq("architecture" => "")
    end

    it "still counts real content typed under CRLF labels" do
      submitted = (template + "Redis, because reads dominate").gsub("\n", "\r\n")

      expect(DailyResponse.normalize_answers({ "architecture" => submitted }, scaffolded_exercise))
        .to eq("architecture" => submitted)
      expect(DailyResponse.answered?("architecture", submitted,
                                     scaffolded_exercise.problem_set["architecture"])).to be true
    end

    it "preserves the labels verbatim once the user has typed under them" do
      filled = template + "Redis"
      expect(DailyResponse.normalize_answers({ "architecture" => filled }, scaffolded_exercise))
        .to eq("architecture" => filled)
    end

    it "leaves untemplated sections untouched" do
      expect(DailyResponse.normalize_answers({ "code_review" => "  the N+1  " }, scaffolded_exercise))
        .to eq("code_review" => "  the N+1  ")
    end

    it "blanks a whitespace-only answer for any kind" do
      expect(DailyResponse.normalize_answers({ "code_review" => "   " }, scaffolded_exercise))
        .to eq("code_review" => "")
    end

    it "drops a section whose kind cannot read what was posted, leaving the draft alone" do
      exercise = user.daily_exercises.create!(
        date: Date.current, generated_at: Time.current,
        problem_set: { "parsons_problem" => { "blocks" => %w[a b c] } }
      )

      expect(DailyResponse.normalize_answers({ "parsons_problem" => "order:0,1,2" }, exercise)).to eq({})
    end

    it "tolerates a nil exercise by falling back to the kind's default labels" do
      pristine = ExerciseSection::Architecture::DEFAULT_SCAFFOLD.join("\n\n\n")
      expect(DailyResponse.normalize_answers({ "architecture" => pristine }, nil))
        .to eq("architecture" => "")
    end
  end

  describe "per-section self-rating predicates" do
    def response_with(section_ratings)
      user.daily_responses.create!(daily_exercise: exercise, date: Date.current,
                                   answers: {}, section_ratings: section_ratings)
    end

    it "treats right_level and too_easy as favorable and too_hard as not" do
      r = response_with("code_review" => "right_level", "pattern" => "too_easy", "challenge" => "too_hard")

      expect(r.self_rating_favorable?("code_review")).to be(true)
      expect(r.self_rating_favorable?("pattern")).to be(true)
      expect(r.self_rating_favorable?("challenge")).to be(false)
    end

    it "is nil-safe for a section with no rating" do
      r = response_with("code_review" => "right_level")

      expect(r.self_rating_for("pattern")).to be_nil
      expect(r.self_rating_favorable?("pattern")).to be(false)
    end
  end

  describe "#ai_rating_for, #ai_rating_favorable?, and #ai_rating_unfavorable?" do
    it "reads the per-section rating out of ai_review, nil-safe when unreviewed or the section is missing" do
      answers = { "code_review" => "a" * 20, "pattern" => "My approach:\n#{"b" * 20}" }
      reviewed = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: answers,
        ai_review: { "code_review" => { "rating" => "developing" }, "pattern" => { "rating" => "strong" } }
      )
      unreviewed = user.daily_responses.create!(daily_exercise: next_exercise, date: Date.current + 1, answers: answers)

      expect(reviewed.ai_rating_for("code_review")).to eq("developing")
      expect(reviewed.ai_rating_favorable?("code_review")).to be(false)
      expect(reviewed.ai_rating_unfavorable?("code_review")).to be(true)

      expect(reviewed.ai_rating_for("pattern")).to eq("strong")
      expect(reviewed.ai_rating_favorable?("pattern")).to be(true)
      expect(reviewed.ai_rating_unfavorable?("pattern")).to be(false)

      expect(reviewed.ai_rating_for("challenge")).to be_nil
      expect(reviewed.ai_rating_favorable?("challenge")).to be(false)
      expect(reviewed.ai_rating_unfavorable?("challenge")).to be(false)

      expect(unreviewed.ai_rating_for("code_review")).to be_nil
      expect(unreviewed.ai_rating_favorable?("code_review")).to be(false)
      expect(unreviewed.ai_rating_unfavorable?("code_review")).to be(false)
    end
  end

  describe "#ai_rating_for on an unanswered section" do
    let(:scaffold_only) { ExerciseSection.find("plan_review").scaffold_template }
    let(:plan_exercise) do
      user.daily_exercises.create!(date: Date.current + 2, generated_at: Time.current,
                                   problem_set: exercise.problem_set.merge("plan_review" => { "question" => "plan-q" }))
    end

    {
      "blank"         => [ "code_review", "" ],
      "scaffold-only" => [ "plan_review", :scaffold ]
    }.each do |label, (section, written)|
      it "is nil for a #{label} answer even with a stored rating" do
        written = scaffold_only if written == :scaffold
        response = user.daily_responses.create!(
          daily_exercise: plan_exercise, date: Date.current + 2, answers: { section => written },
          ai_review: { section => { "rating" => "strong" } }
        )

        expect(response.ai_rating_for(section)).to be_nil
        expect(response.ai_rating_favorable?(section)).to be(false)
        expect(response.ai_rating_unfavorable?(section)).to be(false)
      end
    end

    it "keeps the stored rating for an answered section" do
      response = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: { "code_review" => "a" * 20, "pattern" => "" },
        ai_review: { "code_review" => { "rating" => "strong" }, "pattern" => { "rating" => "strong" } }
      )

      expect(response.ai_rating_for("code_review")).to eq("strong")
      expect(response.ai_rating_for("pattern")).to be_nil
    end

    it "keeps the stored rating for a short answer, since it is still an answer" do
      response = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: { "code_review" => "N+1?" },
        ai_review: { "code_review" => { "rating" => "developing" } }
      )

      expect(response.ai_rating_for("code_review")).to eq("developing")
      expect(response.ai_rating_unfavorable?("code_review")).to be(true)
    end
  end

  describe "#difficulty_for" do
    # Nothing validates a review payload on the way in, so this reader is the boundary for provider drift.
    it "returns the stored assessment only when the level is one this app defines" do
      response = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: {
          "code_review" => { "rating" => "solid",
                             "difficulty" => { "level" => "demanding", "reason" => "The bug hides behind a callback." } },
          "pattern"     => { "rating" => "solid",
                             "difficulty" => { "level" => "brutal", "reason" => "Off-vocabulary." } },
          "challenge"   => { "rating" => "solid", "difficulty" => "demanding" }
        }
      )

      expect(response.difficulty_for("code_review"))
        .to eq("level" => "demanding", "reason" => "The bug hides behind a callback.")
      expect(response.difficulty_for("pattern")).to be_nil
      expect(response.difficulty_for("challenge")).to be_nil
    end

    it "is nil for a section with no assessment and for an unreviewed response" do
      reviewed = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: { "code_review" => { "rating" => "solid" } }
      )
      unreviewed = user.daily_responses.create!(daily_exercise: next_exercise, date: Date.current + 1, answers: {})

      expect(reviewed.difficulty_for("code_review")).to be_nil
      expect(reviewed.difficulty_for("pattern")).to be_nil
      expect(unreviewed.difficulty_for("code_review")).to be_nil
    end

    it "bounds the reason on read, not only on write, for rows that bypass the writer" do
      response = user.daily_responses.create!(
        daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: {
          "code_review" => { "difficulty" => { "level" => "moderate", "reason" => "x" * 500 } },
          "pattern"     => { "difficulty" => { "level" => "moderate", "reason" => [ "not", "a", "sentence" ] } },
          "challenge"   => { "difficulty" => { "level" => "moderate", "reason" => "  padded  " } }
        }
      )

      expect(response.difficulty_for("code_review")["reason"].length)
        .to eq(DailyResponse::MAX_DIFFICULTY_REASON_LENGTH)
      expect(response.difficulty_for("pattern")["reason"]).to eq("")
      expect(response.difficulty_for("challenge")["reason"]).to eq("padded")
    end

    it "shares no word with the AI grade or self-rating vocabularies" do
      overlap = DailyResponse::DIFFICULTY_LEVELS &
                (DailyResponse::AI_RATING_FAVORABLE + DailyResponse::AI_RATING_UNFAVORABLE +
                 DailyResponse::SELF_RATINGS)

      expect(overlap).to be_empty
    end
  end

  describe "#improved_code_visible?" do
    def submit(concept:, date:)
      ex = user.daily_exercises.create!(date: date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "concept" => concept } })
      user.daily_responses.create!(daily_exercise: ex, date: date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20 }, concept_tags: { "code_review" => concept })
    end

    it "hides improved_code on the first exposure and reveals it on the second" do
      first  = submit(concept: "n_plus_one", date: Date.current - 3)
      second = submit(concept: "n_plus_one", date: Date.current - 1)

      expect(first.improved_code_visible?("code_review")).to be(false)
      expect(second.improved_code_visible?("code_review")).to be(true)
    end

    it "is ungated for a blank or 'other' concept" do
      ex = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "concept" => "other" } })
      r = user.daily_responses.create!(daily_exercise: ex, date: Date.current, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20 }, concept_tags: { "code_review" => "other" })
      expect(r.improved_code_visible?("code_review")).to be(true)
    end

    it "is ungated for a section with no concept tag" do
      ex = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => {} })
      r = user.daily_responses.create!(daily_exercise: ex, date: Date.current, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20 }, concept_tags: {})
      expect(r.improved_code_visible?("code_review")).to be(true)
    end

    def submit_pattern(concept:, date:)
      ex = user.daily_exercises.create!(date: date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "pattern" => { "concept" => concept } })
      user.daily_responses.create!(daily_exercise: ex, date: date, submitted_at: Time.current,
        answers: { "pattern" => "x" * 20 }, concept_tags: { "pattern" => concept })
    end

    it "applies the same first-exposure rule to the pattern section" do
      first  = submit_pattern(concept: "service_objects", date: Date.current - 3)
      second = submit_pattern(concept: "service_objects", date: Date.current - 1)

      expect(first.improved_code_visible?("pattern")).to be(false)
      expect(second.improved_code_visible?("pattern")).to be(true)
    end

    # plan_review is the only kind where the reader's bucket can disagree with the exposure index's.
    def submit_plan_review(concept:, date:)
      ex = user.daily_exercises.create!(date: date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "plan_review" => { "concept" => concept } })
      user.daily_responses.create!(daily_exercise: ex, date: date, submitted_at: Time.current,
        answers: { "plan_review" => "x" * 20 }, concept_tags: { "plan_review" => concept })
    end

    it "reveals the revised plan on a repeat exposure, despite plan_review's own bucket" do
      first  = submit_plan_review(concept: "scope_creep", date: Date.current - 3)
      second = submit_plan_review(concept: "scope_creep", date: Date.current - 1)

      expect(first.improved_code_visible?("plan_review")).to be(false)
      expect(second.improved_code_visible?("plan_review")).to be(true)
    end

    it "is always false for the architecture section, even on a repeat exposure" do
      first  = submit(concept: "service_boundaries", date: Date.current - 3)
      second = submit(concept: "service_boundaries", date: Date.current - 1)
      expect(first.improved_code_visible?("architecture")).to be(false)
      expect(second.improved_code_visible?("architecture")).to be(false)
    end

    describe "#improved_code_visible? for security_review" do
      it "is not excluded like architecture — it follows the normal concept-exposure gate" do
        exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
          problem_set: { "security_review" => { "concept" => "xss_prevention" } })
        response = DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
          answers: { "security_review" => "x" * 20 },
          concept_tags: { "security_review" => "xss_prevention" })

        expect(response.improved_code_visible?("security_review")).to be false
      end
    end
  end

  describe "#fully_reviewed?" do
    def exercise_with_three_sections
      user = User.create!(email: "fr_test@example.com")
      DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current,
        language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s" },
          "pattern"     => { "title" => "t", "question" => "q" },
          "challenge"   => { "question" => "q" }
        }
      )
    end

    it "is false when ai_review is blank" do
      exercise = exercise_with_three_sections
      response = DailyResponse.create!(user: exercise.user, daily_exercise: exercise, date: Date.current, answers: {})
      expect(response).not_to be_fully_reviewed
    end

    it "is false when only some sections are present" do
      exercise = exercise_with_three_sections
      response = DailyResponse.create!(
        user: exercise.user, daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: { "code_review" => { "rating" => "solid" } }
      )
      expect(response).not_to be_fully_reviewed
    end

    it "is true when every exercise section is present in ai_review" do
      exercise = exercise_with_three_sections
      response = DailyResponse.create!(
        user: exercise.user, daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: {
          "code_review" => { "rating" => "solid" },
          "pattern"     => { "rating" => "solid" },
          "challenge"   => { "rating" => "solid" }
        }
      )
      expect(response).to be_fully_reviewed
    end
  end

  describe "#reviewing?" do
    def response_claimed_at(reviewing_since)
      user = User.create!(email: "reviewing-#{SecureRandom.hex(3)}@example.com")
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } }
      )
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: {}, reviewing_since: reviewing_since)
    end

    it "is false with no claim" do
      expect(response_claimed_at(nil)).not_to be_reviewing
    end

    it "is true while a fresh claim is held" do
      expect(response_claimed_at(10.seconds.ago)).to be_reviewing
    end

    it "is false once the claim has gone stale" do
      expect(response_claimed_at((DailyResponse::REVIEW_CLAIM_STALE_AFTER + 1.minute).ago)).not_to be_reviewing
    end
  end

  describe "#replace_blocker" do
    def response_with(**attributes)
      user = User.create!(email: "blocker-#{SecureRandom.hex(3)}@example.com")
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } }
      )
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {}, **attributes)
    end

    it "is nil for a draft no review has touched" do
      expect(response_with.replace_blocker).to be_nil
    end

    it "is :reviewed once a review is stored, even while a claim is held" do
      response = response_with(ai_review: { "code_review" => { "rating" => "solid" } }, reviewing_since: 10.seconds.ago)

      expect(response.replace_blocker).to eq(:reviewed)
    end

    it "is :reviewing while a fresh claim is held" do
      expect(response_with(reviewing_since: 10.seconds.ago).replace_blocker).to eq(:reviewing)
    end

    it "is nil once an unfinished claim has gone stale" do
      stale = (DailyResponse::REVIEW_CLAIM_STALE_AFTER + 1.minute).ago

      expect(response_with(reviewing_since: stale).replace_blocker).to be_nil
    end
  end

  describe "#section_reviewed?" do
    it "is true only for a section with a Hash entry in ai_review" do
      user = User.create!(email: "sr_test@example.com")
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } }
      )
      response = DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current, answers: {},
        ai_review: { "code_review" => { "rating" => "solid" } }
      )
      expect(response.section_reviewed?("code_review")).to be(true)
      expect(response.section_reviewed?("pattern")).to be(false)
    end
  end

  describe "capped appends" do
    let(:user) { User.create!(email: "caps@example.com") }
    let(:response) do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                       problem_set: { "code_review" => { "question" => "q" } })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {})
    end

    def fill_follow_ups(row, count)
      count.times do |i|
        row.review_follow_ups.create!(section: "code_review", role: :user, content: "q#{i}")
        row.review_follow_ups.create!(section: "code_review", role: :assistant, content: "a#{i}")
      end
    end

    describe "#append_alternate!" do
      it "appends and returns how many are left" do
        expect(response.append_alternate!("code_review", "first")).to eq(DailyResponse::MAX_ALTERNATES_PER_SECTION - 1)
        expect(response.reload.review_alternates["code_review"]).to eq([ "first" ])
      end

      it "counts what is left only after it holds the row lock" do
        expect(response).to receive(:lock!).ordered.and_call_original
        expect(response).to receive(:alternates_left).ordered.and_call_original

        response.append_alternate!("code_review", "first")
      end

      it "returns :capped without writing when another request filled the cap after this copy was read" do
        stale = DailyResponse.find(response.id)
        full = Array.new(DailyResponse::MAX_ALTERNATES_PER_SECTION) { |i| "other #{i}" }
        response.update!(review_alternates: { "code_review" => full })

        expect(stale.append_alternate!("code_review", "late")).to eq(:capped)
        expect(response.reload.review_alternates["code_review"]).to eq(full)
      end
    end

    describe "#alternates_left" do
      it "counts down from the cap as alternates are stored" do
        expect { response.append_alternate!("code_review", "first") }
          .to change { response.alternates_left("code_review") }.by(-1)
      end
    end

    describe "#append_follow_up!" do
      it "stores the question and answer in order and returns how many are left" do
        expect(response.append_follow_up!("code_review", question: "why?", answer: "because"))
          .to eq(DailyResponse::MAX_FOLLOW_UPS_PER_SECTION - 1)
        expect(response.reload.follow_up_turns("code_review").map { |t| [ t.role, t.content ] })
          .to eq([ [ "user", "why?" ], [ "assistant", "because" ] ])
      end

      it "counts what is left only after it holds the row lock" do
        expect(response).to receive(:lock!).ordered.and_call_original
        expect(response).to receive(:follow_ups_left).ordered.and_call_original

        response.append_follow_up!("code_review", question: "why?", answer: "because")
      end

      it "returns :capped without writing when another request filled the cap after this copy was read" do
        stale = DailyResponse.find(response.id)
        expect(stale.follow_ups_left("code_review")).to eq(DailyResponse::MAX_FOLLOW_UPS_PER_SECTION)
        fill_follow_ups(response, DailyResponse::MAX_FOLLOW_UPS_PER_SECTION)

        expect(stale.append_follow_up!("code_review", question: "late?", answer: "late")).to eq(:capped)
        expect(response.review_follow_ups.count).to eq(DailyResponse::MAX_FOLLOW_UPS_PER_SECTION * 2)
      end
    end

    describe "#follow_up_turns" do
      it "keeps only the section's turns, breaking a created_at tie by id so an answer never sorts before its question" do
        same_time = Time.current
        answer = response.review_follow_ups.create!(section: "code_review", role: :assistant, content: "a", created_at: same_time)
        question = response.review_follow_ups.create!(section: "code_review", role: :user, content: "q", created_at: same_time)
        response.review_follow_ups.create!(section: "pattern", role: :user, content: "other")

        expect(response.reload.follow_up_turns("code_review")).to eq([ answer, question ])
      end
    end

    describe "#follow_ups_left" do
      it "counts only the questions asked in that section" do
        fill_follow_ups(response, 1)

        expect(response.follow_ups_left("code_review")).to eq(DailyResponse::MAX_FOLLOW_UPS_PER_SECTION - 1)
        expect(response.follow_ups_left("pattern")).to eq(DailyResponse::MAX_FOLLOW_UPS_PER_SECTION)
      end
    end
  end
end
