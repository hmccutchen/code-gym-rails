require "rails_helper"

RSpec.describe LevelSuggestion::Evidence do
  include AuthHelpers

  let(:user) { create_user_with_key }
  let(:today) { Date.new(2026, 10, 14) }
  before { travel_to(Time.utc(2026, 10, 14, 12)) }

  def day(days_ago, sections = { "code_review" => { rung: "junior" } }, owner: user, **attributes)
    date = today - days_ago
    exercise = DailyExercise.create!(
      user: owner, date: date, generated_at: Time.current,
      problem_set: sections.transform_values do |section|
        { "question" => "q", "snippet" => "s", "pitched_at" => section[:rung], "eased" => section[:eased] }.compact
      end
    )
    DailyResponse.create!(
      user: owner, daily_exercise: exercise, date: date, submitted_at: Time.current, section_aids: { "sections" => {}, "recorded" => true },
      concept_tags: sections.keys.to_h do |kind|
        concepts = ConceptBucket.vocabulary_for(ConceptBucket.for(kind, "ruby_rails"))
        [ kind, concepts[date.jd % concepts.size] ]
      end,
      answers: sections.transform_values { |section| section.fetch(:answered, true) ? "a" * 20 : "" },
      section_ratings: sections.transform_values { |section| section.fetch(:self, "right_level") }.compact,
      ai_review: sections.reject { |_, section| section[:unreviewed] }.transform_values do |section|
        rubric = ReviewedSectionResults::RUBRIC_VERSION unless section[:unstamped]
        { "rating" => section.fetch(:ai, "solid"), "correct" => "c", "rubric" => rubric }.compact
      end,
      **attributes
    )
  end

  def save_demand(response, rung: "junior")
    exercise = response.daily_exercise
    section = exercise.problem_set.fetch("code_review").merge("question" => "Explain the repeated query cost.")
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => section))
    observation = DemandJudgment.read({ "status" => "matches", "artifact_quote" => section.fetch("question"),
      "reason" => "The task requires identifying repeated queries." }, kind: ExerciseSection.for("code_review"), section: section, rung: rung)
    exercise.update!(plan_notes: { "kind_rungs" => { "code_review" => rung }, "demand_judgments" => { "code_review" => observation } })
  end

  it "projects only verified status and withholds stale artifact evidence" do
    response = day(1)
    save_demand(response)
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to eq("matches")
    response.daily_exercise.update!(problem_set: response.daily_exercise.problem_set.deep_merge("code_review" => { "question" => "Changed artifact question." }))
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
  end

  it "retains results with absent observations or requested and recorded rung disagreement" do
    response = day(1)
    save_demand(response)
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to eq("matches")
    save_demand(response, rung: "senior")
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
    response.daily_exercise.update!(plan_notes: { "kind_rungs" => { "code_review" => "junior" }, "demand_judgments" => { "code_review" => { "status" => "matches" } } })
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
    response.daily_exercise.update!(plan_notes: {})
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
  end

  it "checks captured modes and account ownership without dropping evidence slots" do
    response = day(1)
    save_demand(response)
    exercise = response.daily_exercise
    raw = exercise.plan_notes.fetch("demand_judgments").fetch("code_review").slice(*DemandJudgment::FIELDS)
    saved = DemandJudgment.read(raw, kind: ExerciseSection.for("code_review"), section: exercise.problem_set.fetch("code_review"), rung: "junior", mode: :application_code)
    notes = exercise.plan_notes.merge("demand_judgments" => { "code_review" => saved }, "demand_modes" => { "code_review" => "application_code" })
    exercise.update!(plan_notes: notes)
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to eq("matches")
    exercise.update!(plan_notes: notes.except("demand_modes"))
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
    exercise.update!(plan_notes: notes, user: create_user_with_key(email: "other-observation@example.com"))
    expect(described_class.for(user).results.fetch("code_review").sole.demand_status).to be_nil
  end

  it "retains unsupported kinds without a verified observation" do
    day(1, { "pattern" => { rung: "junior" } })
    expect(described_class.for(user).results.fetch("pattern").sole.demand_status).to be_nil
  end

  it "flags only objections that still match the graded claim and rating" do
    response = day(1)
    response.update!(ai_review: response.ai_review.deep_merge("code_review" => { "missed" => [ "The query count was missed." ] }))
    objection = response.review_objections.create!(section_key: "code_review", missed_index: 0,
      graded_rating: "developing", graded_claim: "The query count was missed.", body: "The answer explains queries.")
    expect(described_class.for(user).results.fetch("code_review").sole.contested).to be(false)
    objection.update!(graded_rating: "solid")
    expect(described_class.for(user).results.fetch("code_review").sole.contested).to be(true)
    expect(response.reload.ai_review.fetch("code_review").fetch("rating")).to eq("solid")
  end

  it "projects each section's normalized help from owned reviewed work" do
    response = day(1, { "code_review" => { rung: "junior" }, "pattern" => { rung: "junior" } },
      section_aids: { "sections" => { "code_review" => { "hint" => true, "duck_cleared" => 1, "raw_message" => "private" } }, "recorded" => true })
    day(2, owner: create_user_with_key(email: "other-help@example.com"),
      section_aids: { "sections" => { "code_review" => { "reference" => true } }, "recorded" => true })
    evidence = described_class.for(user)
    expect(evidence.results.fetch("code_review").sole.aids).to eq(response.section_aids_record.section("code_review"))
    expect(evidence.results.fetch("pattern").sole.aids).to have_attributes(recorded: true, hint: false, reference: false, duck_turns: 0)
    expect(evidence.results.fetch("code_review").sole.aids.to_h).not_to have_key("raw_message")
  end

  [ {}, { "recorded" => true }, { "sections" => [], "recorded" => true } ].each do |stored|
    it "keeps malformed or missing help history unknown: #{stored.inspect}" do
      day(1, section_aids: stored)
      expect(described_class.for(user).results.fetch("code_review").sole.aids.recorded).to be(false)
    end
  end

  it "groups results by kind in date order, independent of insertion order" do
    day(1, { "code_review" => { rung: "senior", self: "too_hard" }, "pattern" => { rung: "junior" } })
    day(3, { "code_review" => { rung: "junior", ai: "strong" } })
    day(2, { "code_review" => { rung: "junior" }, "pattern" => { rung: "senior" } })

    results = described_class.for(user).results

    expect(results.keys).to contain_exactly("code_review", "pattern")
    expect(results["code_review"].map(&:date)).to eq([ today - 1, today - 2, today - 3 ])
    expect(results["pattern"].map(&:date)).to eq([ today - 1, today - 2 ])
    expect(results["code_review"].first).to have_attributes(
      level: "senior", ai_rating: "solid", self_rating: "too_hard"
    )
    expect(results["code_review"].last.ai_rating).to eq("strong")
  end

  it "leaves out skipped, eased, historically unstamped and unreviewed sections" do
    day(1, { "code_review" => { rung: "junior", answered: false } })
    day(2, { "code_review" => { rung: "junior", eased: true } })
    day(3, { "code_review" => {} })
    day(4, { "code_review" => { rung: "junior", unreviewed: true }, "pattern" => { rung: "junior", answered: false } })

    expect(described_class.for(user).results).to eq({})
  end

  it "excludes guided work from the evidence used to describe breadth" do
    guided = day(1)
    guided.daily_exercise.update!(problem_set: guided.daily_exercise.problem_set.deep_merge("code_review" => { "support_mode" => "guided" }))
    day(2)

    expect(described_class.for(user).results.fetch("code_review").map(&:date)).to eq([ today - 2 ])
  end

  it "leaves out a review graded before the rubric" do
    day(1, { "code_review" => { rung: "junior", unstamped: true }, "pattern" => { rung: "junior" } })

    expect(described_class.for(user).results.keys).to eq([ "pattern" ])
  end

  it "gives each kind at most one result per day" do
    sections = { "code_review" => { rung: "junior" }, "design_comparison" => { rung: "junior" } }
    (0..4).each { |days_ago| day(days_ago, sections) }

    described_class.for(user).results.each_value do |results|
      expect(results.map(&:date)).to eq(results.map(&:date).uniq)
    end
  end

  it "accepts historical stamps without an eased field" do
    response = day(1)
    expect(response.daily_exercise.problem_set["code_review"]).not_to have_key("eased")
    expect(described_class.for(user).results["code_review"].size).to eq(1)
  end

  # An off-list AI rating is not evidence, so its too_hard self-rating cannot drive a back step alone.
  [ "excellent", "SOLID", { "level" => "solid" }, 3 ].each do |rating|
    it "ignores an AI rating outside the closed list: #{rating.inspect}" do
      day(1, { "code_review" => { rung: "senior", ai: rating, self: "too_hard" } })

      expect(described_class.for(user).results).to eq({})
    end
  end

  it "ignores missing AI ratings even when the self-rating says too_hard" do
    day(1, { "code_review" => { rung: "senior", ai: nil, self: "too_hard" } })

    expect(described_class.for(user).results).to eq({})
  end

  it "retains a result with no self-rating, judged on its AI rating alone" do
    day(1, { "code_review" => { rung: "junior", self: nil } })

    result = described_class.for(user).results.fetch("code_review").sole
    expect(result.self_rating).to be_nil
    expect(result).to be_ai_favourable
    expect(result).not_to be_too_hard
  end

  it "reads only the active alternate sections, even when others have answers and ratings" do
    sections = %w[code_review architecture challenge plan_review ambiguity_hunt].index_with { { rung: "junior" } }
    response = day(1, sections)

    expect(response.daily_exercise.active_section_keys.size).to eq(3)
    expect(described_class.for(user).results.keys).to eq(response.daily_exercise.active_section_keys)
  end

  it "ignores orphaned answers and uses the existing answer completion rule" do
    response = day(1, { "code_review" => { rung: "junior" }, "pattern" => { rung: "junior" } })
    response.update!(answers: { "code_review" => "  ", "pattern" => "a" * 20, "architecture" => "a" * 20 })

    expect(described_class.for(user).results.keys).to eq([ "pattern" ])
  end

  it "excludes drafts and other users' responses" do
    day(1, submitted_at: nil)
    day(2, owner: create_user_with_key(email: "other@example.com"))

    evidence = described_class.for(user)
    expect(evidence.results).to eq({})
    expect(evidence.newest_date).to be_nil
  end

  it "reports the newest eligible result date, ignoring review-only activity" do
    day(3)
    day(2, { "code_review" => { rung: "junior", answered: false } })
    day(1, ai_review: {})
    day(0, ai_review: nil)

    evidence = described_class.for(user)
    expect(evidence.newest_date).to eq(today - 3)
    expect(evidence.results["code_review"].map(&:date)).to eq([ today - 3 ])
  end

  it "has no newest date when no response has a review" do
    day(1, ai_review: {})
    day(0, ai_review: nil)

    expect(described_class.for(user).newest_date).to be_nil
  end

  it "returns empty evidence for a user without responses" do
    evidence = described_class.for(user)
    expect(evidence.results).to eq({})
    expect(evidence.newest_date).to be_nil
  end

  it "retains more than sixty qualifying days inside the date bound and preloads candidate exercises" do
    (1..61).each { |days_ago| day(days_ago) }
    day(179)
    day(180)
    day(0, ai_review: {})
    user.reload
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/SELECT.*"daily_(responses|exercises)"/) }
    evidence = nil

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      evidence = described_class.for(user)
    end

    expect(evidence.results["code_review"].map(&:date)).to eq(((1..61).to_a + [ 179 ]).map { |n| today - n })
    expect(evidence.newest_date).to eq(today - 1)
    expect(queries.size).to eq(2)
    expect(queries.first).to include("LIMIT")
    expect(queries.first).to include("daily_responses.date >=")
    puts "PRACTICE_MEASUREMENT own_kind_history_rows=#{evidence.results.values.sum(&:size)} queries=#{queries.size} calendar_days=#{LevelSuggestion::EVIDENCE_DAYS}"
  end

  it "backfills strict results past more than sixty ineligible reviewed days" do
    65.times { |n| day(n, { "code_review" => { rung: "junior", eased: true } }) }
    5.times { |n| day(65 + n) }
    evidence = described_class.for(user)
    expect(evidence.results.fetch("code_review").map(&:date)).to eq((65..69).map { |n| today - n })
    expect(evidence.newest_date).to eq(today - 65)
  end

  it "backfills both adaptation readers past supplementary days without losing delivered history" do
    65.times do |n|
      row = day(n)
      row.daily_exercise.update!(problem_set: row.daily_exercise.problem_set.deep_merge("code_review" => { "purpose" => "Find the trap" }))
    end
    10.times { |n| day(65 + n) }
    expect(described_class.for(user).newest_date).to eq(today - 65)
    expect(described_class.for(user).results.fetch("code_review").size).to eq(10)
    expect(user.recent_performance.map { |entry| entry[:date] }).to eq((65..74).map { |n| (today - n).to_s })
    expect(user.recent_delivered_content.first[:date]).to eq(today.to_s)
  end

  it "projects mixed weekend completion over core even with a pending bug answer" do
    row = day(0, { "code_review" => { rung: "junior", unreviewed: true }, "pattern" => { rung: "junior" } }, concept_tags: {})
    row.daily_exercise.update!(problem_set: row.daily_exercise.problem_set.deep_merge("code_review" => { "purpose" => "Find the trap" }))
    expect(user.recent_performance.sole).to include(
      sections: [ { key: "pattern", self_rating: "right_level", ai_rating: "solid" } ],
      completion: { answered: 1, total: 1, skipped_sections: [] })
  end

  it "does not materialize unstamped response days before the newest strict result" do
    day(2)
    day(1, { "code_review" => { rung: "junior", unstamped: true } })
    counts = Hash.new(0)
    callback = ->(*, payload) { counts[payload[:class_name]] += payload[:record_count] }

    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(callback, "instantiation.active_record") do
        expect(described_class.for(user).newest_date).to eq(today - 2)
      end
    end
    expect(counts.slice("DailyResponse", "DailyExercise")).to eq("DailyResponse" => 1, "DailyExercise" => 1)
  end

  describe "LevelSuggestion.for" do
    before { user.update!(section_kind_levels: { "code_review" => "junior" }) }

    it "delegates stored evidence and preferences to the proposal decision without writing" do
      5.times { |n| day(n) }
      attributes = user.attributes

      proposal = LevelSuggestion.for(user)

      expect(proposal).to eq(LevelSuggestion::Proposal.new(
        basis: :own,
        steps: [ LevelSuggestion::Step.new(kind: "code_review", from: "junior", to: "mid_level", results_at_level: 5,
                                           favourable: 5, too_hard: 0) ]
      ))
      expect(user.reload.attributes).to eq(attributes)
    end

    it "passes locks and cutoffs to the proposal decision" do
      5.times { |n| day(n) }
      user.update!(locked_section_kinds: [ "code_review" ])
      expect(LevelSuggestion.for(user)).to be_nil

      user.update!(locked_section_kinds: [], level_suggestion_cutoffs: {
        "code_review" => { "level" => "junior", "through" => (today - 2).iso8601 }
      })
      expect(LevelSuggestion.for(user)).to be_nil
    end

    it "returns no proposal when there is no evidence" do
      expect(LevelSuggestion.for(user)).to be_nil
    end
  end

  describe "LevelSuggestion.for on an account without targets" do
    it "reads an untargeted kind at the skill level" do
      user.update_column(:skill_level, "mid_level")
      5.times { |n| day(n, { "code_review" => { rung: "mid_level" } }) }

      expect(LevelSuggestion.for(user).steps.map { |step| [ step.kind, step.from, step.to ] })
        .to eq([ %w[code_review mid_level senior] ])
    end

    it "lets a target win over the skill level" do
      user.update_columns(skill_level: "mid_level", section_kind_levels: { "code_review" => "junior" })
      5.times { |n| day(n, { "code_review" => { rung: "mid_level" } }) }

      expect(LevelSuggestion.for(user)).to be_nil
    end

    it "counts a cutoff only at the kind's rung" do
      user.update_columns(skill_level: "mid_level", level_suggestion_cutoffs: {
        "code_review" => { "level" => "junior", "through" => today.iso8601 }
      })
      5.times { |n| day(n, { "code_review" => { rung: "mid_level" } }) }
      expect(LevelSuggestion.for(user)).not_to be_nil

      user.update!(level_suggestion_cutoffs: { "code_review" => { "level" => "mid_level", "through" => today.iso8601 } })
      expect(LevelSuggestion.for(user)).to be_nil
    end

    [ [ 4, false ], [ 5, true ] ].each do |normal_days, steps|
      it "#{steps ? 'steps' : 'does not step'} a kind with one eased result and #{normal_days} normal ones" do
        user.update_column(:skill_level, "junior")
        day(0, { "code_review" => { rung: "junior", eased: true } })
        normal_days.times { |n| day(n + 1, { "code_review" => { rung: "junior" } }) }

        kinds = LevelSuggestion.for(user)&.steps&.map(&:kind).to_a

        expect(kinds.include?("code_review")).to eq(steps)
      end
    end

    it "offers nothing at a principal engineer skill level" do
      user.update_column(:skill_level, "principal_engineer")
      5.times { |n| day(n, { "code_review" => { rung: "principal_engineer" } }) }

      expect(LevelSuggestion.for(user)).to be_nil
    end
  end
end
