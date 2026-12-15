require "rails_helper"

RSpec.describe "Level suggestion proposals", type: :request do
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }

  # Seeded without a save's cutoffs, so no cutoff hides the evidence the examples build.
  def track_user(levels = ExerciseSection.offered_keys.index_with { "junior" })
    create_user_with_key.tap { |user| user.update_columns(section_kind_levels: levels) }
  end

  # sections maps a kind to its rung, or to { rung:, ai:, self: } when a day needs other ratings.
  def reviewed_day(user, date, sections, too_hard: [])
    sections = sections.transform_values { |section| section.is_a?(Hash) ? section : { rung: section } }
    exercise = DailyExercise.create!(
      user: user, date: date, generated_at: Time.current,
      problem_set: sections.to_h do |kind, section|
        concepts = ConceptVocabulary.for_section(kind, "ruby_rails")
        [ kind, { "question" => "q", "snippet" => "s", "pitched_at" => section[:rung], "concept" => concepts[date.jd % concepts.size] } ]
      end
    )
    DailyResponse.create!(
      user: user, daily_exercise: exercise, date: date, submitted_at: Time.current, section_aids: { "sections" => {}, "recorded" => true },
      concept_tags: exercise.problem_set.transform_values { |section| section["concept"] },
      answers: sections.transform_values { "a" * 20 },
      section_ratings: sections.to_h { |key, section| [ key, section[:self] || (too_hard.include?(key) ? "too_hard" : "right_level") ] },
      ai_review: sections.transform_values do |section|
        { "rating" => section.fetch(:ai, "solid"), "correct" => "c", "rubric" => ReviewedSectionResults::RUBRIC_VERSION }
      end
    )
  end

  def reviewed_window(user, sections, ending: Date.current, count: LevelSuggestion::WINDOW)
    count.times { |ago| reviewed_day(user, ending - ago, sections) }
  end

  def proposed_kinds
    Nokogiri::HTML(response.body).css("#level-suggestion [data-kind]").map { |element| element["data-kind"] }
  end

  def proposal_text
    Nokogiri::HTML(response.body).at_css("#level-suggestion")&.text.to_s
  end

  def apply_levels(user, levels)
    patch profile_path, params: {
      user: { section_kind_levels: levels, section_kind_preferences_version: user.reload.section_kind_preferences_version }
    }.to_json, headers: json
    expect(response).to have_http_status(:ok)
  end

  def dismiss(kinds)
    post level_suggestion_dismissal_path, params: { kinds: kinds }.to_json, headers: json
  end

  around { |example| travel_to(Time.utc(2026, 10, 14, 15)) { example.run } }

  def kind_name(key) = I18n.t("sections.#{key}.name")

  it "withholds contested offers and refuses an older Apply while retaining manual choice" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior", "pattern" => "junior" })
    login_as(user)
    get root_path
    expect(proposed_kinds).to include("code_review")
    work = user.daily_responses.order(:date).last
    work.update!(ai_review: work.ai_review.deep_merge("code_review" => { "missed" => [ "The query count was missed." ] }))
    claim = ReviewObjection.claims_for(work, "code_review").sole
    expect(ReviewObjection.record(user: user, response_id: work.id, section: "code_review", claim_token: claim.token, body: "The answer already counts queries.")).to eq(:saved)
    get root_path
    expect(proposed_kinds).to eq([ "pattern" ])
    patch profile_path, params: { user: { section_kind_levels: { code_review: "mid_level", pattern: "mid_level" },
      section_kind_preferences_version: user.reload.section_kind_preferences_version },
      level_suggestion_steps: [ { kind: "code_review", from: "junior", to: "mid_level" }, { kind: "pattern", from: "junior", to: "mid_level" } ] }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(user.reload.kind_rungs.fetch("code_review")).to eq("junior")
    expect(user.reload.kind_rungs.fetch("pattern")).to eq("junior")
    expect(user.level_suggestion_events).to be_empty
    apply_levels(user, { code_review: "mid_level" })
    expect(user.reload.kind_rungs.fetch("code_review")).to eq("mid_level")
  end

  it "offers one rung up after five code reviews, counting the favourable ones from the evidence" do
    user = track_user
    reviewed_day(user, Date.current - 4, { "code_review" => { rung: "junior", ai: "developing" } })
    reviewed_window(user, { "code_review" => "junior" }, count: 4)
    login_as(user)

    get root_path

    expect(proposal_text).to include("4 of your last 5 Code Review sections were reviewed solid or better. " \
                                     "Try Code Review at mid-level?")
    expect(proposal_text).to include("5 distinct concepts", I18n.l(Date.current - 4, format: :long), I18n.l(Date.current, format: :long))
    expect(proposed_kinds).to eq([ "code_review" ])
    step = Nokogiri::HTML(response.body).at_css("#level-suggestion [data-step]")
    expect(step["data-to"]).to eq("mid_level")
    expect(step.at_css(".hint").text).to include("5 distinct concepts")
    expect(step.at_css(".level-suggestion-demand").text).to include("No verified observation for this level: 5 results.", "Model observations for tasks requested at junior:")
    expect(step.at_css(".level-suggestion-help").text).to include("No in-app help was recorded on 5 results.")
    expect(Nokogiri::HTML(response.body).css("#level-suggestion [data-remove-step]")).to be_empty
    box = Nokogiri::HTML(response.body).at_css("#level-suggestion")
    expect(JSON.parse(box["data-level-suggestion-levels-value"])).to eq(user.section_kind_levels)
    expect(box["data-level-suggestion-version-value"]).to eq(user.reload.section_kind_preferences_version.to_s)
    expect(box["data-level-suggestion-url-value"]).to eq(profile_path)
    expect(box["data-level-suggestion-dismiss-url-value"]).to eq(level_suggestion_dismissal_path)
  end

  it "shows recorded and unknown help inside each offered kind's removable step" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior", "pattern" => "junior" })
    rows = user.daily_responses.order(date: :desc).to_a
    rows[0].update!(section_aids: { "sections" => { "code_review" => { "hint" => true, "reference" => true }, "pattern" => { "duck_turns" => 1 } }, "recorded" => true })
    rows[1].update!(section_aids: { "sections" => { "code_review" => { "duck_cleared" => 1 } }, "recorded" => true })
    rows[2].update!(section_aids: { "sections" => {}, "recorded" => true })
    rows.drop(3).each { |row| row.update!(section_aids: {}) }
    login_as(user)
    get root_path

    page = Nokogiri::HTML(response.body)
    code = page.at_css('#level-suggestion [data-kind="code_review"] .level-suggestion-help')
    pattern = page.at_css('#level-suggestion [data-kind="pattern"] .level-suggestion-help')
    expect(code.text).to include("A hint was recorded on 1 result.", "A reference was recorded on 1 result.",
      "Use of the thinking partner was recorded on 1 result.", "No in-app help was recorded on 1 result.", "Help use was not recorded for 2 results.")
    expect(pattern.text).to include("Use of the thinking partner was recorded on 1 result.", "No in-app help was recorded on 2 results.", "Help use was not recorded for 2 results.")
    expect(pattern.text).not_to include("A hint", "A reference")
    expect(proposed_kinds).to contain_exactly("code_review", "pattern")
    expect(proposal_text).not_to include("independently", "unassisted")
  end

  it "shows verified model observations only in their matching removable kind step" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior", "pattern" => "junior" })
    exercise = user.daily_responses.order(date: :desc).first.daily_exercise
    section = exercise.problem_set.fetch("code_review").merge("question" => "Explain this repeated query cost.")
    saved = DemandJudgment.read({ "status" => "below", "artifact_quote" => section.fetch("question"),
      "reason" => "This task requires only a simple query count." }, kind: ExerciseSection.for("code_review"), section: section, rung: "junior")
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => section),
      plan_notes: { "kind_rungs" => { "code_review" => "junior" }, "demand_judgments" => { "code_review" => saved } })
    login_as(user)
    get root_path
    page = Nokogiri::HTML(response.body)
    code = page.at_css('#level-suggestion [data-kind="code_review"] .level-suggestion-demand')
    pattern = page.at_css('#level-suggestion [data-kind="pattern"] .level-suggestion-demand')
    expect(code.text).to include("Below the requested difficulty: 1 result.", "No verified observation for this level: 4 results.")
    expect(pattern.text).to include("No verified observation for this level: 5 results.")
    expect(pattern.text).not_to include("Below the requested difficulty")
    expect(proposal_text).not_to include(saved.fetch("reason"), saved.fetch("artifact_quote"))
    expect(proposed_kinds).to contain_exactly("code_review", "pattern")
  end

  it "reports repeated and unrecorded concepts within a qualifying varied window" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior" })
    concept = ConceptBucket.vocabulary_for("ruby_rails").first
    user.daily_responses.each { |day| day.update!(concept_tags: { "code_review" => concept }) }
    user.daily_responses.order(:date).first.update!(concept_tags: {})
    user.daily_responses.order(:date).last.update!(concept_tags: { "code_review" => ConceptBucket.vocabulary_for("ruby_rails").second })
    login_as(user)

    get root_path

    expect(proposal_text).to include("2 distinct concepts", "1 result has no recorded concept")
    expect(proposed_kinds).to eq([ "code_review" ])
  end

  it "offers nothing on four results, however good" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior" }, count: LevelSuggestion::WINDOW - 1)
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "ignores results graded before the rubric" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior" })
    user.daily_responses.find_by!(date: Date.current - 4).tap do |day|
      day.update!(ai_review: { "code_review" => day.ai_review["code_review"].except("rubric") })
    end
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "lists several kinds moving to the same level in one card, each with its own keep button" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior", "pattern" => "junior" })
    login_as(user)

    get root_path

    expect(proposal_text).to include("These sections can move up to mid-level:",
                                     "Code Review: 5 of your last 5 were reviewed solid or better",
                                     "Pattern of the Month: 5 of your last 5 were reviewed solid or better")
    expect(proposed_kinds).to eq(%w[code_review pattern])
    steps = Nokogiri::HTML(response.body).css("#level-suggestion [data-step]")
    steps.each do |step|
      expect(step.at_css(".hint").text).to include("#{kind_name(step["data-kind"])} evidence covers")
    end
    buttons = Nokogiri::HTML(response.body).css("#level-suggestion [data-remove-step]")
    expect(buttons.map(&:text)).to eq([ "Keep at junior", "Keep at junior" ])
    expect(buttons.map { |button| button["aria-label"] }).to eq(
      [ "Keep #{kind_name("code_review")} at junior", "Keep #{kind_name("pattern")} at junior" ]
    )
  end

  it "offers a mid-level kind senior, and keeps kinds bound for another level out of its card" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "mid_level"))
    reviewed_window(user, { "code_review" => "mid_level", "pattern" => "junior" })
    login_as(user)

    get root_path

    expect(proposal_text).to include("5 of your last 5 Code Review sections were reviewed solid or better. " \
                                     "Try Code Review at senior?")
    expect(proposed_kinds).to eq([ "code_review" ])
    expect(Nokogiri::HTML(response.body).at_css("#level-suggestion [data-step]")["data-to"]).to eq("senior")
  end

  it "offers nothing to a senior kind with good results, since principal engineer is never suggested" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "senior"))
    reviewed_window(user, { "code_review" => "senior" })
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "lists no kind without five results of its own, even when another kind is targeted higher" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "senior"))
    reviewed_window(user, { "code_review" => "senior", "pattern" => "junior" }, count: LevelSuggestion::WINDOW - 1)
    reviewed_day(user, Date.current - 4, { "code_review" => "senior" })
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "describes a step back honestly when only two results exist" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "senior"))
    [ 1, 0 ].each do |ago|
      reviewed_day(user, Date.current - ago, { "code_review" => { rung: "senior", ai: "developing", self: "too_hard" } })
    end
    login_as(user)

    get root_path

    expect(proposal_text).to include("2 of your last 2 Code Review sections at senior felt too hard. " \
                                     "Move Code Review to mid-level?")
    expect(Nokogiri::HTML(response.body).at_css("#level-suggestion [data-step]")["data-to"]).to eq("mid_level")
  end

  it "counts a step back over the latest three when more results exist" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "mid_level"))
    reviewed_window(user, { "code_review" => { rung: "mid_level", ai: "developing", self: "too_hard" } }, count: 2)
    reviewed_window(user, { "code_review" => "mid_level" }, ending: Date.current - 2, count: 3)
    login_as(user)

    get root_path

    expect(proposal_text).to include("2 of your last 3 Code Review sections at mid-level felt too hard. " \
                                     "Move Code Review to junior?")
  end

  it "offers no step back when the AI rated every too-hard result solid or better" do
    user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("code_review" => "senior"))
    reviewed_window(user, { "code_review" => { rung: "senior", ai: "strong", self: "too_hard" } }, count: 2)
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "offers no step up when two of the latest three felt too hard" do
    user = track_user
    reviewed_window(user, { "code_review" => { rung: "junior", self: "too_hard" } }, count: 2)
    reviewed_window(user, { "code_review" => "junior" }, ending: Date.current - 2, count: 3)
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "sends a card of several kinds to Setup with every kind and their shared level" do
    user = track_user
    user.update!(level_suggestion_answers: LevelSuggestion::IN_PLACE_ANSWERS)
    reviewed_window(user, { "code_review" => "junior", "pattern" => "junior" })
    login_as(user)

    get root_path

    link = Nokogiri::HTML(response.body).at_css("#level-suggestion [data-change-in-setup]")
    expect(link["href"]).to eq(setup_path(suggested: %w[code_review pattern], suggested_level: "mid_level", anchor: "exercise-mix"))
    expect(Nokogiri::HTML(response.body).css("#level-suggestion [data-remove-step]")).to be_empty
  end

  it "does not offer a locked kind" do
    user = track_user
    user.update!(locked_section_kinds: [ "code_review" ])
    reviewed_window(user, { "code_review" => "junior" })
    login_as(user)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  it "does not compute or render a proposal before submission" do
    user = track_user
    reviewed_window(user, { "code_review" => "junior" })
    user.daily_responses.find_by!(date: Date.current).update!(submitted_at: nil, ai_review: {})
    login_as(user)
    expect(LevelSuggestion).not_to receive(:for)

    get root_path

    expect(response.body).not_to include("level-suggestion")
  end

  [ true, false ].each do |chosen|
    it "suggests a move to an account with no targets, #{chosen ? "with" : "without"} a recorded track choice" do
      user = create_user_with_key(track_chosen: chosen)
      reviewed_window(user, { "code_review" => "junior" })
      login_as(user)

      get root_path

      expect(proposed_kinds).to eq([ "code_review" ])
      step = Nokogiri::HTML(response.body).at_css("#level-suggestion [data-step]")
      expect([ step["data-from"], step["data-to"] ]).to eq(%w[junior mid_level])
    end
  end

  it "keeps suggesting step-backs after every kind reaches senior" do
    user = track_user(ExerciseSection.offered_keys.index_with { "senior" }.merge("pattern" => "mid_level"))
    login_as(user)
    apply_levels(user, user.section_kind_levels.merge("pattern" => "senior"))
    travel 2.days
    reviewed_window(user, { "pattern" => { rung: "senior", ai: "developing", self: "too_hard" } }, count: 2)
    login_as(user)

    get root_path

    expect(proposal_text).to include("Move #{kind_name("pattern")} to mid-level?")
  end

  it "does not flap across a senior to mid-level to senior cycle" do
    levels = ExerciseSection.offered_keys.index_with { "junior" }.merge("architecture" => "senior")
    user = track_user(levels)
    reviewed_window(user, { "architecture" => "mid_level" }, ending: Date.current - 2)
    reviewed_window(user, { "architecture" => { rung: "senior", ai: "developing", self: "too_hard" } }, count: 2)
    login_as(user)
    get root_path
    expect(proposal_text).to include("Move #{kind_name("architecture")} to mid-level?")
    apply_levels(user, levels.merge("architecture" => "mid_level"))

    get root_path
    expect(response).to have_http_status(:ok)
    expect(proposed_kinds).not_to include("architecture")

    LevelSuggestion::WINDOW.times do
      travel 1.day
      reviewed_day(user, Date.current, { "architecture" => "mid_level" })
    end
    login_as(user)
    get root_path
    expect(proposed_kinds).to eq([ "architecture" ])
    expect(proposal_text).to include("Try #{kind_name("architecture")} at senior?")
    apply_levels(user, levels)

    travel 1.day
    reviewed_day(user, Date.current, { "code_review" => "junior" })
    get root_path
    expect(response).to have_http_status(:ok)
    expect(proposed_kinds).not_to include("architecture")
  end

  it "refuses Apply from a stale dashboard without losing the newer settings" do
    user = track_user
    version = user.section_kind_preferences_version
    login_as(user)
    user.update!(locked_section_kinds: [ "pattern" ])

    patch profile_path, params: { user: {
      section_kind_levels: user.section_kind_levels.merge("code_review" => "senior"),
      section_kind_preferences_version: version
    } }.to_json, headers: json

    expect(response).to have_http_status(:conflict)
    expect(user.reload.section_kind_levels["code_review"]).to eq("junior")
    expect(user.locked_section_kinds).to eq([ "pattern" ])
    expect(user.level_suggestion_cutoffs).to eq({})
  end

  it "keeps the senior targets on the final Apply" do
    user = track_user(ExerciseSection.offered_keys.index_with { "senior" }.merge("pattern" => "mid_level"))
    login_as(user)
    apply_levels(user, user.section_kind_levels.merge("pattern" => "senior"))

    expect(user.reload.section_kind_levels.values.uniq).to eq([ "senior" ])
  end

  describe "Not now" do
    it "stores the server's newest reviewed date for every posted kind, only on this user" do
      user = track_user
      other = create_user_with_key(email: "other@example.com")
      reviewed_day(user, Date.current - 1, { "code_review" => "junior" })
      login_as(user)

      post level_suggestion_dismissal_path, params: {
        kinds: %w[code_review architecture], through: "2099-01-01", user_id: other.id
      }.to_json, headers: json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("dismissed" => %w[code_review architecture])
      expect(user.reload.level_suggestion_cutoffs).to eq(
        "code_review" => { "level" => "junior", "through" => (Date.current - 1).iso8601 },
        "architecture" => { "level" => "junior", "through" => (Date.current - 1).iso8601 }
      )
      expect(other.reload.level_suggestion_cutoffs).to eq({})
    end

    it "uses the user's today when no reviewed evidence exists" do
      user = track_user
      user.update!(time_zone: "Tokyo")
      login_as(user)

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs.dig("pattern", "through")).to eq("2026-10-15")
    end

    [ nil, [], "pattern", [ nil ], [ {} ], [ "unknown" ], %w[pattern unknown] ].each do |kinds|
      it "refuses malformed or unknown kinds #{kinds.inspect} atomically" do
        user = track_user
        login_as(user)
        dismiss(kinds)

        expect(response).to have_http_status(:unprocessable_content)
        expect(user.reload.level_suggestion_cutoffs).to eq({})
      end
    end

    it "refuses an unknown registry key even if historical stored levels contain it" do
      user = track_user
      user.update_column(:section_kind_levels, user.section_kind_levels.merge("unknown" => "junior"))
      login_as(user)
      dismiss([ "unknown" ])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.level_suggestion_cutoffs).to eq({})
    end

    it "refuses a kind targeted at principal engineer" do
      user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("architecture" => "principal_engineer"))
      login_as(user)
      dismiss(%w[pattern architecture])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.level_suggestion_cutoffs).to eq({})
    end

    it "refuses an untargeted kind whose skill level is principal engineer" do
      user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.except("architecture"))
      user.update_column(:skill_level, "principal_engineer")
      login_as(user)
      dismiss(%w[pattern architecture])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.level_suggestion_cutoffs).to eq({})
    end

    it "sets aside an untargeted kind at the rung its skill level gives it" do
      user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.except("architecture"))
      login_as(user)
      dismiss(%w[architecture])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs["architecture"]).to include("level" => "junior")
    end

    it "sets aside a kind at mid-level" do
      user = track_user(ExerciseSection.offered_keys.index_with { "junior" }.merge("pattern" => "mid_level"))
      login_as(user)

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs["pattern"]).to eq("level" => "mid_level", "through" => Date.current.iso8601)
    end

    it "sets aside a kind for a user off the track" do
      user = create_user_with_key
      login_as(user)
      dismiss([ "code_review" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs["code_review"]).to include("level" => "junior")
    end

    it "requires authentication" do
      dismiss([ "code_review" ])
      expect(response).to redirect_to(login_path)
    end

    it "keeps a cutoff another request wrote while this one was running" do
      user = track_user
      login_as(user)
      concurrent = { "architecture" => { "level" => "junior", "through" => Date.current.iso8601 } }
      allow(LevelSuggestion::Evidence).to receive(:for).and_wrap_original do |original, *args, **options|
        User.find(user.id).update_column(:level_suggestion_cutoffs, concurrent)
        original.call(*args, **options)
      end

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs).to eq(
        concurrent.merge("pattern" => { "level" => "junior", "through" => Date.current.iso8601 })
      )
    end

    it "keeps a newer same-kind dismissal when an older evidence read finishes last" do
      user = track_user
      reviewed_day(user, Date.current - LevelSuggestion::WINDOW, { "code_review" => "junior" })
      login_as(user)
      other_tab = ActionDispatch::Integration::Session.new(Rails.application)
      other_tab.post login_path, params: { email: user.email }
      other_tab.post verify_login_code_path, params: { code: user.reload.generate_login_code! }
      advanced = false
      allow(LevelSuggestion::Evidence).to receive(:for).and_wrap_original do |original, *args, **options|
        evidence = original.call(*args, **options)
        unless advanced
          advanced = true
          reviewed_window(user, { "code_review" => "junior" })
          other_tab.post level_suggestion_dismissal_path, params: { kinds: [ "code_review" ] }.to_json, headers: json
          expect(other_tab.response).to have_http_status(:ok)
          expect(user.reload.level_suggestion_cutoffs.dig("code_review", "through")).to eq(Date.current.iso8601)
        end
        evidence
      end

      dismiss([ "code_review" ])

      expect(response).to have_http_status(:ok)
      aggregate_failures do
        expect(user.reload.level_suggestion_cutoffs.dig("code_review", "through")).to eq(Date.current.iso8601)
        expect(LevelSuggestion.for(user)).to be_nil
      end
    end

    it "keeps a level-change cutoff later than the latest review" do
      user = track_user
      reviewed_day(user, Date.current - 1, { "code_review" => "junior" })
      login_as(user)
      apply_levels(user, user.section_kind_levels.merge("pattern" => "senior"))

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs["pattern"]).to eq(
        "level" => "senior", "through" => Date.current.iso8601
      )
    end

    it "advances an older cutoff at the same level" do
      user = track_user
      user.update!(level_suggestion_cutoffs: { "pattern" => { "level" => "junior", "through" => "2026-10-12" } })
      reviewed_day(user, Date.current - 1, { "code_review" => "junior" })
      login_as(user)

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs["pattern"]).to eq("level" => "junior", "through" => "2026-10-13")
    end

    [ nil, "junk", [], {}, { "through" => "2099-01-01" }, { "level" => "junior" },
      { "level" => "junior", "through" => "not a date" },
      { "level" => "junior", "through" => "2099-02-30" },
      { "level" => "senior", "through" => "2099-01-01" } ].each do |entry|
      it "replaces an inapplicable historical cutoff #{entry.inspect}" do
        user = track_user
        user.update!(level_suggestion_cutoffs: { "pattern" => entry })
        reviewed_day(user, Date.current - 1, { "code_review" => "junior" })
        login_as(user)

        dismiss([ "pattern" ])

        expect(response).to have_http_status(:ok)
        expect(user.reload.level_suggestion_cutoffs["pattern"]).to eq("level" => "junior", "through" => "2026-10-13")
      end
    end

    it "uses a target another request changed before taking the lock" do
      user = track_user
      reviewed_day(user, Date.current - 1, { "code_review" => "junior" })
      login_as(user)
      changed = false
      allow(LevelSuggestion::Evidence).to receive(:for).and_wrap_original do |original, *args, **options|
        unless changed
          changed = true
          fresh = User.find(user.id)
          levels = fresh.section_kind_levels.merge("pattern" => "senior")
          ProfileUpdate.new(fresh, ActionController::Parameters.new(user: { section_kind_levels: levels })).save
        end
        original.call(*args, **options)
      end

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:ok)
      expect(user.reload.level_suggestion_cutoffs.dig("pattern", "level")).to eq("senior")
      expect(user.level_suggestion_cutoffs.dig("pattern", "through")).to eq(Date.current.iso8601)
    end

    it "rechecks the rung after another request changes the skill level" do
      user = create_user_with_key
      login_as(user)
      allow(LevelSuggestion::Evidence).to receive(:for).and_wrap_original do |original, *args, **options|
        User.find(user.id).update!(skill_level: "principal_engineer")
        original.call(*args, **options)
      end

      dismiss([ "pattern" ])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.level_suggestion_cutoffs).to eq({})
    end
  end
end
