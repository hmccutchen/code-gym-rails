require "rails_helper"

RSpec.describe "Level suggestion steps the card showed", type: :request do
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:user) { create_user_with_key }

  around { |example| travel_to(Time.utc(2026, 10, 14, 15)) { example.run } }

  before { login_as(user) }

  def step(kind, from, to) = { kind: kind, from: from, to: to }

  def change_track(level)
    post profile_track_preview_path, params: { user: { skill_level: level } }.to_json, headers: json
    confirmation = response.parsed_body.fetch("track_change")
    patch profile_path, params: { user: { skill_level: level }, track_change: confirmation }.to_json, headers: json
    expect(response).to have_http_status(:ok)
  end

  def apply(levels, steps, version: user.reload.section_kind_preferences_version)
    patch profile_path, params: {
      user: { section_kind_levels: levels, section_kind_preferences_version: version },
      level_suggestion_steps: steps
    }.to_json, headers: json
  end

  def dismiss(kinds, steps, reason: "not_now")
    post level_suggestion_dismissal_path, params: { kinds: kinds, reason: reason, steps: steps }.to_json, headers: json
  end

  it "rejects a shown increase after successful breadth changes, with no partial writes" do
    reviewed_level_days(user, "code_review", "junior", 5)
    expect(LevelSuggestion.for(user)).to be_present
    concept = ConceptBucket.vocabulary_for("ruby_rails").first
    user.daily_responses.each { |day| day.update!(concept_tags: { "code_review" => concept }) }
    before = user.reload.attributes
    apply({ "code_review" => "mid_level", "pattern" => "senior" }, [ step("code_review", "junior", "mid_level") ])
    expect(response).to have_http_status(:conflict)
    expect(user.reload.attributes).to eq(before)
    expect(user.level_suggestion_events).to be_empty
  end

  it "revalidates the no-help corroborator after newer assisted work displaces it" do
    reviewed_level_days(user, "code_review", "junior", 5, ending: Date.current - 1)
    user.daily_responses.order(:date).offset(1).each do |row|
      row.update!(section_aids: { "sections" => { "code_review" => { "hint" => true } }, "recorded" => true })
    end
    expect(LevelSuggestion.for(user)).to be_present
    reviewed_level_day(user, Date.current, { "code_review" => { rung: "junior", aids: { "duck_cleared" => 1 } } })
    before = user.reload.attributes
    apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])
    expect(response).to have_http_status(:conflict)
    expect(user.reload.attributes).to eq(before)
    expect(user.level_suggestion_events).to be_empty
  end

  it "preserves accepted moves and stored evidence when later breadth is insufficient" do
    reviewed_level_days(user, "code_review", "junior", 5)
    version = user.reload.section_kind_preferences_version
    apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ], version: version)
    expect(response).to have_http_status(:ok)
    event = user.level_suggestion_events.sole.attributes
    original = user.daily_responses.order(:id).map { |day| day.attributes.slice("answers", "ai_review", "mastery_application") }
    user.daily_responses.each { |day| day.update!(concept_tags: {}) }
    expect(LevelSuggestion.for(user.reload)).to be_nil
    apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ], version: version)
    expect(response).to have_http_status(:conflict)
    expect(user.reload.section_kind_levels).to eq("code_review" => "mid_level")
    expect(user.level_suggestion_events.sole.attributes).to eq(event)
    expect(user.daily_responses.order(:id).map { |day| day.attributes.slice("answers", "ai_review", "mastery_application") }).to eq(original)
  end

  it "cannot use another owner's varied concepts for a shown increase" do
    other = create_user_with_key(email: "breadth-other@example.com")
    reviewed_level_days(other, "code_review", "junior", 5)
    apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])
    expect(response).to have_http_status(:conflict)
    expect(user.reload.section_kind_levels).to eq({})
    expect(user.level_suggestion_events).to be_empty
  end

  describe "descriptive demand on Apply" do
    [ *DemandJudgment::STATUSES, nil ].each do |status|
      it "accepts a shown increase after only demand changes to #{status || 'unverified'}" do
        reviewed_level_days(user, "code_review", "junior", 5)
        exercise = user.daily_responses.order(date: :desc).first.daily_exercise
        section = exercise.problem_set.fetch("code_review").merge("question" => "Explain the repeated query cost.")
        observation = DemandJudgment.read({ "status" => "matches", "artifact_quote" => section.fetch("question"),
          "reason" => "The task requires identifying repeated queries." },
          kind: ExerciseSection.for("code_review"), section: section, rung: "junior")
        notes = { "kind_rungs" => { "code_review" => "junior" }, "demand_judgments" => { "code_review" => observation } }
        exercise.update!(problem_set: exercise.problem_set.merge("code_review" => section), plan_notes: notes)
        shown = LevelSuggestion.for(user)
        expect(shown.steps.sole.to).to eq("mid_level")
        records = user.daily_responses.order(:id).map(&:attributes)

        raw = observation.slice(*DemandJudgment::FIELDS).merge("status" => status,
          "artifact_quote" => status == "uncertain" ? "" : section.fetch("question"))
        changed = DemandJudgment.read(raw, kind: ExerciseSection.for("code_review"), section: section, rung: "junior") if status
        expect(changed).to be_present if status
        exercise.update!(plan_notes: notes.merge("demand_judgments" => changed ? { "code_review" => changed } : {}))
        expect(LevelSuggestion.for(user.reload)).to eq(shown)
        apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])

        expect(response).to have_http_status(:ok)
        expect(user.reload.section_kind_levels).to eq("code_review" => "mid_level")
        expect(user.level_suggestion_events.count).to eq(1)
        expect(user.daily_responses.order(:id).map(&:attributes)).to eq(records)
      end
    end
  end

  describe "current eligibility on Apply" do
    def offered_up
      reviewed_level_days(user, "code_review", "junior", 5, ending: Date.current - 1)
      expect(LevelSuggestion.for(user)).to be_present
    end

    def expect_stale_apply(from: "junior", to: "mid_level")
      original = user.reload.attributes
      records = user.daily_responses.order(:id).map(&:attributes)
      apply({ "code_review" => to, "pattern" => "senior" }, [ step("code_review", from, to) ])
      expect(response).to have_http_status(:conflict)
      expect(user.reload.attributes).to eq(original)
      expect(user.daily_responses.where(id: records.map { |record| record.fetch("id") }).order(:id).map(&:attributes)).to eq(records)
      expect(user.level_suggestion_events).to be_empty
    end

    it "rejects a retained review reducing four favourable results to three despite surviving breadth" do
      reviewed_level_day(user, Date.current - 6, { "code_review" => { rung: "junior" } })
      reviewed_level_days(user, "code_review", "junior", 3, ending: Date.current - 2)
      reviewed_level_day(user, Date.current - 1, { "code_review" => { rung: "junior", ai: "developing" } })
      expect(LevelSuggestion.for(user)).to be_present
      reviewed_level_day(user, Date.current, { "code_review" => { rung: "junior", ai: "developing" } })
      reader = LevelSuggestion.new(levels: user.kind_rungs, locked: [], results: LevelSuggestion::Evidence.for(user).results,
        cutoffs: {}, today: Date.current)
      expect(reader.successful_breadth?("code_review")).to be(true)
      expect_stale_apply
    end

    it "rejects the second too-hard rating even when both new AI reviews are favourable" do
      reviewed_level_days(user, "code_review", "junior", 4, ending: Date.current - 2)
      reviewed_level_day(user, Date.current - 1, { "code_review" => { rung: "junior", self: "too_hard" } })
      expect(LevelSuggestion.for(user)).to be_present
      reviewed_level_day(user, Date.current, { "code_review" => { rung: "junior", self: "too_hard" } })
      expect_stale_apply
    end

    it "rejects a once-fresh offer after its newest result ages thirty days" do
      offered_up
      travel 29.days
      login_as(user)
      expect_stale_apply
    end

    it "rejects evidence consumed by a newer cutoff" do
      offered_up
      user.update!(level_suggestion_cutoffs: { "code_review" => { "level" => "junior", "through" => Date.current.iso8601 } })
      expect_stale_apply
    end

    it "rejects a lower offer after new reviews displace its too-hard results" do
      user.update!(skill_level: "mid_level")
      reviewed_level_days(user, "code_review", "mid_level", 2, ending: Date.current - 3, ai: "developing", self: "too_hard")
      expect(LevelSuggestion.for(user).basis).to eq(:struggling)
      reviewed_level_days(user, "code_review", "mid_level", 3)
      expect_stale_apply(from: "mid_level", to: "junior")
    end

    it "rejects a lower offer when all remaining too-hard results are AI-favourable" do
      user.update!(skill_level: "mid_level")
      reviewed_level_day(user, Date.current - 4, { "code_review" => { rung: "mid_level", ai: "developing", self: "too_hard" } })
      reviewed_level_day(user, Date.current - 3, { "code_review" => { rung: "mid_level", self: "too_hard" } })
      reviewed_level_day(user, Date.current - 2, { "code_review" => { rung: "mid_level" } })
      expect(LevelSuggestion.for(user).basis).to eq(:struggling)
      reviewed_level_day(user, Date.current, { "code_review" => { rung: "mid_level", self: "too_hard" } })
      expect_stale_apply(from: "mid_level", to: "junior")
    end

    it "rejects an offer when the oldest required result passes the evidence date boundary" do
      [ 0, 1, 2, 3, 179 ].each do |age|
        reviewed_level_day(user, Date.current - age, { "code_review" => { rung: "junior" } })
      end
      expect(LevelSuggestion.for(user)).to be_present
      travel 1.day
      expect_stale_apply
    end

    it "accepts the selected kind even when another kind now has a higher-priority lower offer" do
      offered_up
      user.update!(section_kind_levels: { "pattern" => "mid_level" })
      reviewed_level_days(user, "pattern", "mid_level", 2, ending: Date.current - 7, ai: "developing", self: "too_hard")
      expect(LevelSuggestion.for(user).basis).to eq(:struggling)
      apply({ "code_review" => "mid_level", "pattern" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])
      expect(response).to have_http_status(:ok)
      expect(user.reload.section_kind_levels["code_review"]).to eq("mid_level")
    end

    it "accepts a selected move after another rung group becomes the current card" do
      user.update!(section_kind_levels: { "pattern" => "mid_level" })
      reviewed_level_days(user, "pattern", "mid_level", 5, ending: Date.current - 6)
      expect(LevelSuggestion.for(user).steps.map(&:kind)).to eq([ "pattern" ])
      reviewed_level_days(user, "code_review", "junior", 5, ending: Date.current - 1)
      expect(LevelSuggestion.for(user).steps.map(&:kind)).to eq([ "code_review" ])
      apply({ "pattern" => "senior" }, [ step("pattern", "mid_level", "senior") ])
      expect(response).to have_http_status(:ok)
      expect(user.reload.section_kind_levels).to eq("pattern" => "senior")
    end

    it "rechecks evidence written just before acquiring the owner lock" do
      offered_up
      expect_any_instance_of(User).to receive(:with_lock).and_wrap_original do |original, *args, &block|
        reviewed_level_days(user, "code_review", "junior", 2, ending: Date.current, self: "too_hard")
        original.call(*args, &block)
      end
      travel 1.day
      expect_stale_apply
    end

    [ :level_suggestions, :locked_section_kinds ].each do |setting|
      it "rejects a shown offer after #{setting} changes" do
        offered_up
        user.update!(section_kind_levels: { "code_review" => "junior" }) if setting == :locked_section_kinds
        user.update!(setting => (setting == :level_suggestions ? false : [ "code_review" ]))
        expect_stale_apply
      end
    end
  end

  describe "Apply" do
    it "writes one target on an account without targets and leaves the skill level alone" do
      reviewed_level_days(user, "code_review", "junior", 5)
      apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])

      expect(response).to have_http_status(:ok)
      expect(user.reload).to have_attributes(section_kind_levels: { "code_review" => "mid_level" }, skill_level: "junior")
      expect(user.level_suggestion_events.sole).to have_attributes(
        kind: "code_review", source: "suggestion", from_level: "junior", to_level: "mid_level"
      )
    end

    it "refuses a step whose level changed since the card was shown, saving nothing" do
      change_track("senior")
      user.level_suggestion_events.delete_all
      cutoffs = user.reload.level_suggestion_cutoffs

      apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ])

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to include("status" => "error", "current" => include("section_kind_levels" => {}))
      expect(user.reload.section_kind_levels).to eq({})
      expect(user.level_suggestion_cutoffs).to eq(cutoffs)
      expect(user.level_suggestion_events).to be_empty
    end

    it "refuses the whole request when one of several steps is stale" do
      user.update!(section_kind_levels: { "pattern" => "mid_level" })

      apply({ "code_review" => "mid_level", "pattern" => "senior" },
            [ step("code_review", "junior", "mid_level"), step("pattern", "junior", "mid_level") ])

      expect(response).to have_http_status(:conflict)
      expect(user.reload.section_kind_levels).to eq("pattern" => "mid_level")
    end

    it "still refuses a stale preference version first" do
      apply({ "code_review" => "mid_level" }, [ step("code_review", "junior", "mid_level") ], version: 999)

      expect(response).to have_http_status(:conflict)
      expect(user.reload.section_kind_levels).to eq({})
    end

    it "refuses a step the request does not save" do
      reviewed_level_days(user, "code_review", "junior", 5)
      apply({ "code_review" => "senior" }, [ step("code_review", "junior", "mid_level") ])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.section_kind_levels).to eq({})
    end

    it "refuses steps that are not one-rung moves" do
      apply({ "code_review" => "senior" }, [ step("code_review", "junior", "senior") ])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.section_kind_levels).to eq({})
    end

    it "labels a level change posted without a step a Setup edit, even when a proposal matches it" do
      reviewed_level_days(user, "code_review", "junior", 5, ending: Date.current - 1)

      apply({ "code_review" => "mid_level" }, nil)

      expect(response).to have_http_status(:ok)
      expect(user.level_suggestion_events.sole).to have_attributes(source: "setup_edit", to_level: "mid_level")
    end
  end

  describe "dismissal" do
    before { user.update!(section_kind_levels: ExerciseSection.offered_keys.index_with { "junior" }) }

    it "stores the move the card showed" do
      dismiss([ "code_review" ], [ step("code_review", "junior", "mid_level") ])

      expect(response).to have_http_status(:ok)
      expect(user.level_suggestion_events.sole).to have_attributes(action: "dismissed", from_level: "junior",
                                                                    to_level: "mid_level")
    end

    it "refuses a step whose level changed since the card was shown, writing nothing" do
      user.update!(section_kind_levels: user.section_kind_levels.merge("code_review" => "mid_level"))
      user.update_column(:level_suggestion_cutoffs, {})
      user.level_suggestion_events.delete_all

      dismiss([ "code_review" ], [ step("code_review", "junior", "mid_level") ])

      expect(response).to have_http_status(:conflict)
      expect(user.reload.level_suggestion_cutoffs).to eq({})
      expect(user.level_suggestion_events).to be_empty
    end

    it "refuses steps that do not match the kinds or are malformed" do
      dismiss([ "code_review" ], [ step("pattern", "junior", "mid_level") ])
      expect(response).to have_http_status(:unprocessable_content)

      dismiss([ "code_review" ], [ step("code_review", "junior", "senior") ])
      expect(response).to have_http_status(:unprocessable_content)

      expect(user.reload.level_suggestion_cutoffs).to eq({})
      expect(user.level_suggestion_events).to be_empty
    end

    it "still accepts a dismissal with no steps from a tab opened before steps were sent" do
      post level_suggestion_dismissal_path, params: { kinds: [ "code_review" ] }.to_json, headers: json

      expect(response).to have_http_status(:ok)
    end
  end

  describe "Setup opened from the card's link" do
    before { user.update!(section_kind_levels: ExerciseSection.offered_keys.index_with { "junior" }) }

    def mix = Nokogiri::HTML(response.body).at_css("#exercise-mix")

    it "renders each highlighted kind's step from its current level" do
      get setup_path(suggested: %w[code_review pattern], suggested_level: "mid_level")

      expect(JSON.parse(mix["data-exercise-mix-suggested-value"])).to eq(
        "code_review" => { "from" => "junior", "to" => "mid_level" },
        "pattern" => { "from" => "junior", "to" => "mid_level" }
      )
    end

    it "leaves out a kind the suggested level is not one rung from" do
      user.update!(section_kind_levels: user.section_kind_levels.merge("pattern" => "principal_engineer"))

      get setup_path(suggested: %w[code_review pattern], suggested_level: "mid_level")

      expect(JSON.parse(mix["data-exercise-mix-suggested-value"]).keys).to eq([ "code_review" ])
    end

    it "renders no steps without a suggestion" do
      get setup_path

      expect(mix["data-exercise-mix-suggested-value"]).to be_nil
    end
  end

  describe "a skill level save" do
    it "takes the row lock, so a Not now written just before it survives" do
      user.update_columns(section_kind_levels: { "pattern" => "senior" })
      concurrent = { "pattern" => { "level" => "senior", "through" => "2026-10-13" } }
      expect_any_instance_of(User).to receive(:with_lock).and_wrap_original do |original, *args, &block|
        User.find(user.id).update_column(:level_suggestion_cutoffs, concurrent)
        original.call(*args, &block)
      end

      change_track("mid_level")

      expect(response).to have_http_status(:ok)
      cutoffs = user.reload.level_suggestion_cutoffs
      expect(cutoffs["code_review"]).to eq("level" => "mid_level", "through" => "2026-10-14")
      expect(cutoffs["pattern"]).to eq(concurrent["pattern"])
    end
  end
end
