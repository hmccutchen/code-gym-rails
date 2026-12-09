require "rails_helper"

RSpec.describe PracticeEvidence do
  include AuthHelpers

  let(:user) { create_user_with_key }

  def response_on(date, rating:, eased: false, self_rating: "right_level")
    exercise = user.daily_exercises.create!(date: date, generated_at: Time.current,
      problem_set: { "pattern" => { "concept" => "memoization", "eased" => eased } })
    user.daily_responses.create!(daily_exercise: exercise, date: date, submitted_at: Time.current,
      answers: { "pattern" => "Use a bounded memoized value." }, section_ratings: { "pattern" => self_rating },
      concept_tags: { "pattern" => "memoization" }, ai_review: { "pattern" => { "rating" => rating } })
  end

  def materialized
    counts = Hash.new(0)
    queries = []
    records = ->(*, payload) { counts[payload[:class_name]] += payload[:record_count] }
    sql = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/SELECT.*"(daily_responses|daily_exercises|section_rating_revisions|review_objections)"/) }
    result = nil
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(records, "instantiation.active_record") do
        ActiveSupport::Notifications.subscribed(sql, "sql.active_record") { result = yield }
      end
    end
    [ result, counts.slice("DailyResponse", "DailyExercise"), queries.size ]
  end

  it "stops after the current kinds and readiness settle, independently of older history" do
    (AdaptationHistory::BATCH_SIZE + 5).times { |index| response_on(Date.current - index - 1, rating: "solid") }
    expected = described_class.for(user, before: Date.current).slice(:initial_reviewed_sets, :pending)
    facts, counts, queries = materialized { described_class.for(user, before: Date.current, kinds: %w[pattern]) }
    expect(facts).to eq(expected.merge(struggle: { "pattern" => false }))
    expect(counts).to eq("DailyResponse" => described_class::FIRST_BATCH_SIZE, "DailyExercise" => described_class::FIRST_BATCH_SIZE)
    expect(queries).to eq(3)
    puts "PRACTICE_MEASUREMENT settled_history=#{counts.to_json} queries=#{queries}"
  end

  it "carries validated readiness but searches beyond a batch for a changed kind's old weak verdict" do
    depth = AdaptationHistory::BATCH_SIZE + 5
    old = response_on(Date.current - depth, rating: "developing")
    (depth - 1).times { |index| response_on(Date.current - index - 1, rating: "solid", eased: true) }
    user.concept_masteries.create!(concept: "memoization", language: "ruby_rails", practice_requests: {
      "pattern" => { "mode" => "support", "source_response_id" => old.id, "requested_at" => Time.current.utc.iso8601(6) }
    })
    facts, counts, queries = materialized do
      described_class.for(user, before: Date.current, kinds: %w[pattern], initial_ready: true)
    end
    expect(facts).to include(initial_reviewed_sets: PracticeSchedule::Turns::INITIAL_REVIEWED_SETS, struggle: { "pattern" => true })
    expect(facts[:pending].sole).to include(kind: "pattern", mode: "support")
    pending_rows = 1
    expect(counts.fetch("DailyResponse")).to eq(depth + pending_rows)
    history_queries = 2 * 3
    pending_queries = 3
    expect(queries).to eq(history_queries + pending_queries)
    puts "PRACTICE_MEASUREMENT deep_weak_history=#{counts.to_json} queries=#{queries}"
    current = response_on(Date.current, rating: "solid")
    current.daily_exercise.update!(problem_set: { "code_review" => { "question" => "q" } })
    current.update!(answers: { "code_review" => "answer" }, ai_review: { "code_review" => { "rating" => "solid" } },
      section_ratings: { "code_review" => "right_level" })
    changed, counts, queries = materialized do
      described_class.for(user, before: Date.tomorrow, kinds: %w[code_review pattern], initial_ready: true)
    end
    expect(changed[:struggle]).to eq("code_review" => false, "pattern" => true)
    expect(counts.fetch("DailyResponse")).to eq(described_class::FIRST_BATCH_SIZE + depth + pending_rows)
    expect(queries).to eq(3 * 3 + pending_queries)
  end

  it "keeps only the opening batch small however deep the old weak verdict sits" do
    first = described_class::FIRST_BATCH_SIZE
    batch = AdaptationHistory::BATCH_SIZE
    [ first, first + 1, first + batch, first + batch + 5 ].each do |depth|
      user.daily_responses.destroy_all
      user.daily_exercises.destroy_all
      response_on(Date.current - depth, rating: "developing")
      (depth - 1).times { |index| response_on(Date.current - index - 1, rating: "solid", eased: true) }
      facts, counts, queries = materialized { described_class.for(user, before: Date.current, kinds: %w[pattern], initial_ready: true) }
      expect(facts[:struggle]).to eq("pattern" => true)
      expect(counts).to eq("DailyResponse" => depth, "DailyExercise" => depth)
      expect(queries).to eq(3 * (1 + ((depth - first) / batch.to_f).ceil)), "depth #{depth}"
    end
  end

  it "moves to full batches after the opening batch even when its days are all unassessed" do
    unassessed = described_class::FIRST_BATCH_SIZE * 2 + 5
    3.times { |index| response_on(Date.current - unassessed - index - 1, rating: "solid") }
    unassessed.times { |index| response_on(Date.current - index - 1, rating: "excellent") }
    facts, counts, queries = materialized { described_class.for(user, before: Date.current, kinds: %w[pattern]) }
    expect(facts).to include(initial_reviewed_sets: PracticeSchedule::Turns::INITIAL_REVIEWED_SETS, struggle: { "pattern" => false })
    expect(counts.fetch("DailyResponse")).to eq(unassessed + 3)
    expect(queries).to eq(2 * 3)
  end

  it "needs no history read when carried readiness and the requested verdict scope are already settled" do
    expect(AdaptationHistory).not_to receive(:page)
    expect(described_class).to receive(:pending_for).with(user).and_return([ { mode: "support" } ])
    expect(described_class.for(user, before: Date.current, kinds: [], initial_ready: true))
      .to eq(initial_reviewed_sets: PracticeSchedule::Turns::INITIAL_REVIEWED_SETS, struggle: {}, pending: [ { mode: "support" } ])
  end

  it "keeps struggle through eased comfort and missing feedback, until normal comfortable success" do
    response_on(Date.current - 4, rating: "developing")
    response_on(Date.current - 3, rating: "strong", eased: true)
    response_on(Date.current - 2, rating: "solid", self_rating: nil)
    facts = described_class.for(user, before: Date.current)
    expect(facts[:initial_reviewed_sets]).to eq(2)
    expect(facts[:struggle]["pattern"]).to be(true)
    response_on(Date.current - 1, rating: "solid")
    expect(described_class.for(user, before: Date.current)[:struggle]["pattern"]).to be(false)
  end

  it "uses only the latest learner correction for future planning and keeps the original grade and rating" do
    reviewed = response_on(Date.yesterday, rating: "solid")
    attributes = { daily_response_id: reviewed.id, section_key: "pattern", created_at: Time.current }
    SectionRatingRevision.insert_all!([ attributes.merge(rating: "too_easy"), attributes.merge(rating: "too_hard") ])
    expect(user.recent_performance.sole[:sections].sole).to include(self_rating: "too_hard", ai_rating: "solid")
    expect(user.concepts_needing_reinforcement.pluck(:concept)).to eq(%w[memoization])
    expect(described_class.for(user, before: Date.current)[:struggle]).to eq("pattern" => true)
    expect(reviewed.reload.self_rating_for("pattern")).to eq("right_level")

    SectionRatingRevision.insert_all!([ attributes.merge(rating: "right_level") ])
    expect(user.recent_performance.sole[:sections].sole[:self_rating]).to eq("right_level")
    expect(user.concepts_needing_reinforcement).to be_empty
    expect(described_class.for(user, before: Date.current)[:struggle]).to eq("pattern" => false)
  end

  it "counts basic core completion rather than rubric, rung or skipped walkthroughs" do
    partial = response_on(Date.current - 4, rating: "solid")
    partial.daily_exercise.update!(problem_set: partial.daily_exercise.problem_set.merge("code_review" => { "snippet" => "x" }))
    partial.update!(answers: partial.answers.merge("code_review" => "A pending answer"))
    bug = response_on(Date.current - 3, rating: "solid")
    bug.daily_exercise.update!(problem_set: { "code_review" => { "purpose" => "Find the trap" } })
    bug.update!(answers: { "code_review" => "Find the bug" }, ai_review: { "code_review" => { "rating" => "solid" } })
    skipped = response_on(Date.current - 2, rating: "solid")
    skipped.daily_exercise.update!(problem_set: skipped.daily_exercise.problem_set.merge("code_review" => { "snippet" => "x" }))
    expect(described_class.for(user, before: Date.current)[:initial_reviewed_sets]).to eq(1)
    partial.update!(ai_review: partial.ai_review.merge("code_review" => { "rating" => "developing" }))
    expect(described_class.for(user, before: Date.current)[:initial_reviewed_sets]).to eq(2)
  end

  describe "historical fixtures across offered kinds" do
    def day(offset, sections, review: {})
      date = Date.current - offset
      exercise = user.daily_exercises.create!(date: date, generated_at: Time.current, section_order: sections.keys,
        problem_set: sections.to_h { |key, facts| [ key, { "concept" => "memoization", "eased" => facts.fetch(:eased, false) } ] })
      user.daily_responses.create!(daily_exercise: exercise, date: date, submitted_at: Time.current,
        answers: sections.transform_values { |facts| facts.fetch(:answer, "A worked answer.") },
        section_ratings: sections.transform_values { |facts| facts.fetch(:self, "right_level") }.compact,
        ai_review: sections.transform_values { |facts| { "rating" => facts.fetch(:rating) } }.merge(review))
    end

    def evidence(kinds, initial_ready: true, before: Date.current)
      described_class.for(user, before: before, kinds: kinds, initial_ready: initial_ready).slice(:initial_reviewed_sets, :struggle)
    end

    let(:offered) { %w[code_review architecture pattern challenge] }

    it "leaves an optional kind with no assessed result absent, after reading every reviewed day" do
      3.times { |index| day(index + 1, { "code_review" => { rating: "solid" }, "architecture" => { rating: "strong" } }) }
      expect(evidence(offered)).to eq(initial_reviewed_sets: 2, struggle: { "code_review" => false, "architecture" => false })
      expect(evidence(%w[challenge])).to eq(initial_reviewed_sets: 2, struggle: {})
    end

    it "keeps an old weak verdict behind neutral, eased, unrated and too-easy-but-eased rows" do
      day(9, { "pattern" => { rating: "solid" } })
      day(8, { "pattern" => { rating: "developing" } })
      day(7, { "pattern" => { rating: "strong", eased: true } })
      day(6, { "pattern" => { rating: "solid", self: nil } })
      day(5, { "pattern" => { rating: "solid", eased: true, self: "too_easy" } })
      day(4, { "code_review" => { rating: "strong" } })
      day(1, { "code_review" => { rating: "beginner" }, "pattern" => { rating: "strong", eased: true } })
      expect(evidence(offered)).to eq(initial_reviewed_sets: 2, struggle: { "code_review" => true, "pattern" => true })
    end

    it "treats too hard as struggle even when the grade is favourable and the work eased" do
      day(3, { "challenge" => { rating: "developing" } })
      day(2, { "challenge" => { rating: "solid" } })
      day(1, { "challenge" => { rating: "strong", eased: true, self: "too_hard" } })
      expect(evidence(%w[challenge])).to eq(initial_reviewed_sets: 2, struggle: { "challenge" => true })
    end

    it "ignores invalid, unanswered and partial reviews and keeps reading for an older valid verdict" do
      day(9, { "challenge" => { rating: "solid" } })
      day(6, { "challenge" => { rating: "beginner", answer: "" } })
      day(5, { "challenge" => { rating: "excellent" } })
      day(4, { "challenge" => { rating: "developing" } }, review: { "challenge" => "developing" })
      day(3, { "challenge" => { rating: "developing" } }, review: { "challenge" => { "rating" => [ "developing" ] } })
      day(2, { "code_review" => { rating: "solid" }, "challenge" => { rating: "developing" } }, review: { "challenge" => { "missed" => [ "x" ] } })
      day(1, { "pattern" => { rating: "beginner" } }, review: { "challenge" => { "rating" => "beginner" } })
      expect(evidence(%w[challenge pattern code_review])).to eq(initial_reviewed_sets: 2,
        struggle: { "challenge" => false, "pattern" => true, "code_review" => false })
    end

    it "counts readiness from complete reviewed days only, past partial and unassessed ones" do
      day(6, { "pattern" => { rating: "solid" } })
      day(5, { "pattern" => { rating: "solid" }, "challenge" => { rating: "solid" } }, review: { "challenge" => { "missed" => [ "x" ] } })
      day(4, { "challenge" => { rating: "excellent" } })
      day(3, { "code_review" => { rating: "solid" } })
      day(2, { "code_review" => { rating: "solid" }, "pattern" => { rating: "solid" } }, review: { "pattern" => {} })
      day(1, { "challenge" => { rating: "beginner", answer: "" } })
      expect(evidence(%w[challenge], initial_ready: false)).to eq(initial_reviewed_sets: 2, struggle: {})
      expect(evidence(%w[challenge], initial_ready: false, before: Date.current - 3)).to eq(initial_reviewed_sets: 1, struggle: {})
      expect(evidence([], initial_ready: false)).to eq(initial_reviewed_sets: 2, struggle: {})
      expect(evidence(offered, initial_ready: false)).to eq(initial_reviewed_sets: 2,
        struggle: { "code_review" => false, "pattern" => false })
    end

    it "reads no more reviewed days for an absent optional kind as the history grows" do
      depth = AdaptationHistory::BATCH_SIZE * 2
      depth.times { |index| day(index + 1, { "code_review" => { rating: "solid" } }) }
      expected = { initial_reviewed_sets: 2, struggle: { "code_review" => false } }
      facts, counts, queries = materialized { evidence(%w[code_review challenge]) }
      expect(facts).to eq(expected)
      expect(counts.fetch("DailyResponse")).to be < AdaptationHistory::BATCH_SIZE
      expect(queries).to be <= 4
      day(depth + 1, { "challenge" => { rating: "developing" } })
      facts, deeper, = materialized { evidence(%w[code_review challenge]) }
      expect(facts).to eq(expected.merge(struggle: { "code_review" => false, "challenge" => true }))
      expect(deeper.fetch("DailyResponse")).to eq(counts.fetch("DailyResponse") + 1)
    end

    it "keeps the newest verdict while readiness is still being counted" do
      day(3, { "pattern" => { rating: "developing" } })
      day(2, { "pattern" => { rating: "solid" } })
      day(1, { "pattern" => { rating: "beginner" } })
      expect(evidence(%w[pattern], initial_ready: false)).to eq(initial_reviewed_sets: 2, struggle: { "pattern" => true })
      expect(evidence(%w[pattern], initial_ready: false, before: Date.current - 1)).to eq(initial_reviewed_sets: 2,
        struggle: { "pattern" => false })
    end

    it "takes the newest verdict for each kind from the same multi-section day" do
      day(2, { "code_review" => { rating: "developing" }, "pattern" => { rating: "solid" } })
      day(1, { "code_review" => { rating: "solid" }, "pattern" => { rating: "beginner" } })
      expect(evidence(offered)).to eq(initial_reviewed_sets: 2, struggle: { "code_review" => false, "pattern" => true })
      expect(evidence(offered, before: Date.current - 1)).to eq(initial_reviewed_sets: 2,
        struggle: { "code_review" => true, "pattern" => false })
    end
  end

  it "reads one bounded string gap only from the owner's matching assessed source" do
    response = response_on(Date.yesterday, rating: "developing")
    response.update!(ai_review: response.ai_review.deep_merge("pattern" => { "missed" => [ "x" * 500, "SECOND SECRET" ] }))
    row = user.concept_masteries.create!(concept: "memoization", language: "ruby_rails", practice_requests: {
      "pattern" => { "mode" => "simplified", "source_response_id" => response.id, "requested_at" => Time.current.utc.iso8601(6) }
    })
    expect(described_class.pending_for(user).sole[:gap]).to eq("x" * described_class::GAP_LIMIT)
    response.update!(ai_review: response.ai_review.deep_merge("pattern" => { "missed" => [ { "secret" => "object" } ] }))
    expect(described_class.pending_for(user).sole[:gap]).to be_nil
    other = create_user_with_key(email: "practice-gap-other@example.com")
    row.update!(user: other)
    expect(described_class.pending_for(other).sole[:gap]).to be_nil
  end

  it "keeps the protected request but omits disputed wording, even when the original repeats it" do
    response = response_on(Date.yesterday, rating: "developing")
    disputed = "The cache omits the user's locale."
    other = "Set an expiry for cached values."
    original = [ "", disputed, "  #{disputed}\u200B  ", other ]
    response.update!(ai_review: { "pattern" => { "rating" => "developing", "missed" => [ "Displayed rewrite" ],
      "graded_prose" => { "missed" => original } } })
    user.concept_masteries.create!(concept: "memoization", language: "ruby_rails", practice_requests: {
      "pattern" => { "mode" => "simplified", "source_response_id" => response.id, "requested_at" => Time.current.utc.iso8601(6) }
    })
    attributes = { daily_response: response, section_key: "pattern", graded_rating: "developing", body: "See the cache key." }

    ReviewObjection.create!(**attributes, missed_index: 2, graded_claim: original.fetch(2))
    expect(described_class.pending_for(user).sole).to include(mode: "simplified", gap: other)
    ReviewObjection.create!(**attributes, missed_index: 3, graded_claim: other)
    expect(described_class.pending_for(user).sole).to include(mode: "simplified", gap: nil)
  end
end
