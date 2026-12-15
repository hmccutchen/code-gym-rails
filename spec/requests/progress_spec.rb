require "rails_helper"

RSpec.describe "Progress", type: :request do
  let(:user) { create_user_with_key }

  before do
    user.update!(language: "ruby_rails")
    login_as(user)
  end

  def reviewed_session(date:, concept:, rung:, section: "code_review", self_rating: "right_level", ai_rating: "solid")
    exercise = DailyExercise.create!(user: user, date: date, generated_at: Time.current, language: "ruby_rails",
                                     problem_set: { section => { "question" => "q", "concept" => concept, "pitched_at" => rung } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: date, submitted_at: Time.current,
                          answers: { section => "x" * 20 }, section_ratings: { section => self_rating },
                          concept_tags: { section => concept }, ai_review: { section => { "rating" => ai_rating } })
  end

  def saved_demand(work, status: "below", reason: "The local task requires tracing an association without a stated system constraint.", quote: "order.customer.name")
    exercise = work.daily_exercise
    section = exercise.problem_set.fetch("code_review").merge("snippet" => "orders.each { |order| order.customer.name }")
    saved = DemandJudgment.read({ "status" => status, "artifact_quote" => quote, "reason" => reason },
      kind: ExerciseSection::CodeReview, section: section, rung: "senior")
    exercise.update!(problem_set: { "code_review" => section }, plan_notes: { "kind_rungs" => { "code_review" => "senior" },
      "demand_judgments" => { "code_review" => saved } })
    saved
  end

  %i[test_file schema_review].each do |mode|
    it "reloads #{mode} evidence only with its independent captured mode" do
      work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
      exercise = work.daily_exercise
      section = exercise.problem_set.fetch("code_review").merge("snippet" => "orders.each { |order| order.customer.name }")
      raw = { "status" => "matches", "artifact_quote" => "order.customer.name", "reason" => "The stated constraints require tracing access before choosing a correction." }
      saved = DemandJudgment.read(raw, kind: ExerciseSection::CodeReview, section: section, rung: "senior", mode: mode)
      notes = { "kind_rungs" => { "code_review" => "senior" }, "demand_modes" => { "code_review" => mode.to_s }, "demand_judgments" => { "code_review" => saved } }
      exercise.update!(problem_set: { "code_review" => section }, plan_notes: notes)
      get progress_path
      expect(response.body).to include(raw.fetch("reason"))
      exercise.update!(plan_notes: notes.except("demand_modes"))
      get progress_path
      expect(response.body).not_to include(raw.fetch("reason"))
    end
  end

  it "shows the verified explanation and cited public text for the frozen reviewed task" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    saved = saved_demand(work)
    get progress_path
    details = Nokogiri::HTML(response.body).at_css(".progress-demand-evidence")
    expect(details.text).to include("required reasoning falls below", saved.fetch("reason"))
    expect(details.at_css("q").text).to eq(saved.fetch("artifact_quote"))

    work.daily_exercise.update!(problem_set: { "code_review" => work.section_data("code_review").merge("question" => "A different question.") })
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"), "required reasoning falls below")
  end

  it "shows an uncertain observation's reason without inventing a citation" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    saved = saved_demand(work, status: "uncertain", quote: "")
    get progress_path
    details = Nokogiri::HTML(response.body).at_css(".progress-demand-evidence")
    expect(details.text).to include("reasoning level is uncertain", saved.fetch("reason"))
    expect(details.css("q")).to be_empty
  end

  it "escapes the judge's explanation and the cited artifact" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    reason = "The task includes <script>alert('reason')</script> as public task text."
    quote = "<img src=x onerror=alert('quote')>"
    exercise = work.daily_exercise
    section = exercise.problem_set.fetch("code_review").merge("snippet" => quote)
    saved = DemandJudgment.read({ "status" => "matches", "artifact_quote" => quote, "reason" => reason },
      kind: ExerciseSection::CodeReview, section: section, rung: "senior")
    exercise.update!(problem_set: { "code_review" => section }, plan_notes: { "kind_rungs" => { "code_review" => "senior" },
      "demand_judgments" => { "code_review" => saved } })
    get progress_path
    details = Nokogiri::HTML(response.body).at_css(".progress-demand-evidence")
    expect(details.text).to include(reason, quote)
    expect(details.css("script, img")).to be_empty
  end

  it "withholds invalid or tampered observations" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    saved = saved_demand(work)
    [ saved.merge("artifact_quote" => "Invented public citation"), saved.merge("rung" => "junior"),
      saved.merge("status" => "unsupported"), "malformed", nil ].each do |invalid|
      work.daily_exercise.update!(plan_notes: { "kind_rungs" => { "code_review" => "senior" }, "demand_judgments" => { "code_review" => invalid } })
      get progress_path
      expect(Nokogiri::HTML(response.body).css(".progress-demand-evidence")).to be_empty
      expect(response.body).not_to include(saved.fetch("reason"))
    end
  end

  it "shows reviewed implementation evidence only with its captured mode and frozen requirements" do
    task = { "question" => "Return unique identifiers without changing the input.", "concept" => "memoization", "pitched_at" => "mid_level" }
    exercise = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
      section_order: [ "challenge" ], problem_set: { "challenge" => task }, plan_notes: {})
    work = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "challenge" => "records.map { |record| record[:id] }.uniq" }, section_ratings: { "challenge" => "right_level" },
      ai_review: { "challenge" => { "rating" => "solid" } })
    saved = DemandJudgment.read({ "status" => "matches", "artifact_quote" => "without changing the input",
      "reason" => "The implementation must preserve caller data while deriving unique identifiers." },
      kind: ExerciseSection::Challenge, section: task, rung: "mid_level", mode: :challenge)
    notes = { "kind_rungs" => { "challenge" => "mid_level" }, "demand_modes" => { "challenge" => "challenge" },
      "demand_judgments" => { "challenge" => saved } }
    exercise.update!(plan_notes: notes)
    get progress_path
    details = Nokogiri::HTML(response.body).at_css(".progress-demand-evidence")
    expect(details.text).to include(saved.fetch("reason"), saved.fetch("artifact_quote"))
    expect(response.body).to include(history_path(review: work.id))
    [ notes.except("demand_modes"), notes.merge("demand_modes" => { "challenge" => "application_code" }) ].each do |invalid|
      exercise.update!(plan_notes: invalid)
      get progress_path
      expect(response.body).not_to include(saved.fetch("reason"))
    end
    exercise.update!(plan_notes: notes, problem_set: { "challenge" => task.merge("question" => "Different requirements.") })
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"))
  end

  it "shows a reviewed Design Comparison observation only with its captured final artifact" do
    task = { "scenario" => "Each customer supplies a new pricing policy every month. Orders currently use the shown discount policy.", "question" => "Which design fits this constraint?",
      "piece_a" => "module Pricing\n  def self.calculate(order) = order.total * 0.9\nend\ndef price(order) = Pricing.calculate(order)", "piece_b" => "class DiscountPolicy\n  def price(order) = order.total * 0.9\nend\ndef price(order) = order.policy.price(order)",
      "concept" => "open_closed", "pitched_at" => "senior" }
    exercise = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
      section_order: [ "design_comparison" ], problem_set: { "design_comparison" => task }, plan_notes: {})
    work = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "design_comparison" => "pick:b\nA policy object contains the changing customer behavior." }, section_ratings: { "design_comparison" => "right_level" },
      ai_review: { "design_comparison" => { "rating" => "solid" } })
    observation = DemandJudgment.read({ "status" => "matches", "artifact_quote" => "new pricing policy",
      "reason" => "The task requires connecting the stated change constraint to the extension boundary." },
      kind: ExerciseSection::DesignComparison, section: task, rung: "senior", mode: :design_comparison)
    notes = { "kind_rungs" => { "design_comparison" => "senior" }, "demand_modes" => { "design_comparison" => "design_comparison" },
      "demand_judgments" => { "design_comparison" => observation } }
    exercise.update!(plan_notes: notes)
    get progress_path
    expect(response.body).to include(observation.fetch("reason"), "new pricing policy", history_path(review: work.id))
    exercise.update!(plan_notes: notes.except("demand_modes"))
    get progress_path
    expect(response.body).not_to include(observation.fetch("reason"))
    exercise.update!(plan_notes: notes, problem_set: { "design_comparison" => task.merge("piece_b" => "Changed public code") })
    get progress_path
    expect(response.body).not_to include(observation.fetch("reason"))
  end

  it "shows a verified ordinary plan observation after review and rejects a changed mode" do
    task = { "plan_excerpt" => "Copy private records into the public database before removing sensitive fields.",
      "question" => "Evaluate the proposed sequence.", "concept" => "unflagged_behavior_change", "pitched_at" => "senior" }
    exercise = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
      section_order: [ "plan_review" ], problem_set: { "plan_review" => task }, plan_notes: {})
    work = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "plan_review" => "Remove private fields before copying records." }, section_ratings: { "plan_review" => "right_level" },
      ai_review: { "plan_review" => { "rating" => "solid" } })
    observation = DemandJudgment.read({ "status" => "matches", "artifact_quote" => "public database",
      "reason" => "The task requires tracing the privacy consequence of the proposed sequence." },
      kind: ExerciseSection::PlanReview, section: task, rung: "senior", mode: :plan_review)
    exercise.update!(plan_notes: { "kind_rungs" => { "plan_review" => "senior" }, "demand_modes" => { "plan_review" => "plan_review" },
      "demand_judgments" => { "plan_review" => observation } })
    get progress_path
    expect(response.body).to include(observation.fetch("reason"), "public database", history_path(review: work.id))
    exercise.update!(plan_notes: exercise.plan_notes.merge("demand_modes" => { "plan_review" => "application_code" }))
    get progress_path
    expect(response.body).not_to include(observation.fetch("reason"))
  end

  it "withholds demand details for unanswered, unreviewed and other learners' work" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    saved = saved_demand(work)
    original_review = work.ai_review
    work.update!(answers: { "code_review" => "" })
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"))
    work.update!(answers: { "code_review" => "Answer restored for review." }, ai_review: {})
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"))
    work.update!(ai_review: original_review)
    work.update_column(:submitted_at, nil)
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"))
    work.update_column(:submitted_at, Time.current)
    login_as(create_user_with_key(email: "other@example.com"))
    get progress_path
    expect(response.body).not_to include(saved.fetch("reason"), saved.fetch("artifact_quote"))
  end

  it "groups concepts exactly as the Learn tab does and links each to its Learn page" do
    get progress_path

    expect(response).to have_http_status(:ok)
    ConceptGroup::NAMED.map(&:first).each { |group| expect(response.body).to include(I18n.t("learn.groups.#{group}")) }
    expect(response.body).to include(learn_concept_path(bucket: "ruby_rails", concept: "n_plus_one"))
  end

  it "shows the rung a concept is held at, and not yet for the rest" do
    reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")

    get progress_path

    expect(response.body).to match(%r{data-concept="n_plus_one"[^>]*data-standing="senior"})
    expect(response.body).to match(%r{data-concept="memoization"[^>]*data-standing="not_yet"})
  end

  it "qualifies historical source evidence inside its closed group without rewriting the standing" do
    work = reviewed_session(date: Date.current - 40, concept: "n_plus_one", rung: "senior")
    work.update!(ai_review: { "code_review" => { "rating" => "solid", "missed" => [ "Edited claim" ],
      "graded_prose" => { "missed" => [ "Original query claim" ] } } },
      section_aids: { "recorded" => true, "sections" => { "code_review" => { "hint" => true } } })
    work.review_objections.create!(section_key: "code_review", missed_index: 0,
      graded_rating: "solid", graded_claim: "Original query claim", body: "My answer covered queries.")
    apply_mastery_review!(work, sections: [ "code_review" ], apply_session_countdown: true, previous_review_keys: [], initiate: true)
    expect(work.mastery_application).to be_present
    retention = user.concept_masteries.create!(concept: "memoization", language: "ruby_rails",
      retention_interval_days: 7, next_retention_check_on: Date.current + 7)
    user.update!(section_kind_levels: { "code_review" => "mid_level" })
    event = user.level_suggestion_events.create!(kind: "code_review", action: "applied", source: "suggestion",
      from_level: "junior", to_level: "mid_level")
    frozen = work.attributes
    saved_retention = retention.attributes
    saved_event = event.attributes
    saved_target = user.section_kind_levels

    get progress_path

    entry = Nokogiri::HTML(response.body).at_css('[data-concept="n_plus_one"]')
    expect(entry["data-standing"]).to eq("senior")
    sources = entry.at_css(".progress-standing-sources")
    expect(sources).to be_present
    expect(sources.text).to include("Code Review", "senior", "Hint recorded", "Supporting assessment contested")
    expect(sources.css("a").map { |link| link["href"] }).to include(history_path(review: work.id))
    expect(sources.ancestors("details.progress-group").sole["open"]).to be_nil
    expect(sources.css("details")).to be_empty
    expect(work.reload.attributes).to eq(frozen)
    expect(retention.reload.attributes).to eq(saved_retention)
    expect(event.reload.attributes).to eq(saved_event)
    expect(user.reload.section_kind_levels).to eq(saved_target)
    expect(response.body).not_to include("Original query claim", "Edited claim", "My answer covered queries.")
  end

  it "distinguishes unknown assistance and supported-only history without claiming independent application" do
    reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    supported = reviewed_session(date: Date.current - 2, concept: "memoization", rung: "junior", section: "pattern")
    supported.daily_exercise.update!(problem_set: { "pattern" => { "question" => "q", "pitched_at" => "junior", "support_mode" => "guided" } })

    get progress_path

    page = Nokogiri::HTML(response.body)
    expect(page.at_css('[data-concept="n_plus_one"] .progress-standing-sources').text).to include("Help use not recorded")
    expect(page.at_css('[data-concept="memoization"]')["data-standing"]).to eq("not_yet")
    expect(page.at_css('[data-concept="memoization"] .progress-standing-sources')).to be_nil
    expect(page.text).to include("historical reviewed evidence", "Guided", "qualifying normal-demand")
    expect(page.text).not_to include("describes now", "independent mastery", "retained understanding", "demonstrated transfer")
    expect(user.level_suggestion_events).to be_empty
  end

  it "shows a concept attempted above its held rung as developing toward the next one" do
    reviewed_session(date: Date.current - 2, concept: "n_plus_one", rung: "junior")
    reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior", ai_rating: "developing")
    reviewed_session(date: Date.current - 3, concept: "memoization", rung: "junior", section: "pattern", self_rating: "too_hard")

    get progress_path

    page = Nokogiri::HTML(response.body)
    n_plus_one = page.at_css('[data-concept="n_plus_one"]')
    expect(n_plus_one["data-standing"]).to eq("developing_mid_level")
    expect(n_plus_one.at_css(".progress-word").text).to eq("developing toward mid-level")
    expect(n_plus_one.css(".progress-rung.held").size).to eq(1)
    expect(n_plus_one.css(".progress-rung.toward").size).to eq(1)
    expect(page.at_css('[data-concept="memoization"]')["data-standing"]).to eq("developing_junior")
    expect(response.body).to include("developing toward junior")
  end

  it "explains developing once in the legend" do
    get progress_path

    legend = Nokogiri::HTML(response.body).css(".progress-legend dt").map(&:text)
    expect(legend).to eq([ "principal", "senior", "mid-level", "junior", "developing", "not yet", "not offered" ])
  end

  # Developing toward junior means nothing is held, so the legend must cover that case too.
  it "describes developing for both a held rung and none held" do
    get progress_path

    developing = Nokogiri::HTML(response.body).css(".progress-legend div")
                         .find { |row| row.at_css("dt").text == "developing" }.at_css("dd").text
    expect(developing).to include("the next rung above the one you hold")
    expect(developing).to include("to junior when you hold none")
  end

  it "summarizes each group by rung counts rather than a percentage" do
    reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")

    get progress_path

    page = Nokogiri::HTML(response.body)
    page.css("style, script").remove
    visible = page.text

    expect(visible).to include("1 senior")
    expect(visible).not_to match(/\d+\s*%/)
    expect(visible.downcase).not_to include("streak")
  end

  it "words a concept no offered section can show as the user's choice, with a way to Setup" do
    user.update!(excluded_section_kinds: [ "architecture" ])

    get progress_path

    expect(response.body).to match(%r{data-concept="sync_vs_async"[^>]*data-standing="not_offered"})
    expect(response.body).to include("not offered")
    expect(response.body).to include(setup_path)
  end

  it "counts a daily kind as offered even when the user had excluded it" do
    user.update!(excluded_section_kinds: [ "architecture" ])
    user.update!(daily_section_kinds: %w[architecture code_review])

    get progress_path

    expect(response.body).to match(%r{data-concept="sync_vs_async"[^>]*data-standing="not_yet"})
  end

  it "shows recorded planning and exercise levels from the learner's reviewed work" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "mid_level")
    work.daily_exercise.update!(plan_notes: { "kind_rungs" => { "code_review" => "senior" } })
    work.daily_exercise.problem_set["code_review"]["eased"] = true
    work.daily_exercise.save!
    get progress_path
    evidence = Nokogiri::HTML(response.body).at_css(".progress-level-evidence")
    expect(evidence["open"]).to be_nil
    expect(evidence.text).to include("Requested level: senior", "Recorded exercise level: mid-level", "Reduced demand")
    expect(evidence.css("a").map { |link| link["href"] }).to eq([ history_path(review: work.id) ])

    user.update!(skill_level: "junior")
    get progress_path
    expect(Nokogiri::HTML(response.body).at_css(".progress-level-evidence").text).to include("Requested level: senior")

    work.daily_exercise.update!(plan_notes: { "kind_rungs" => { "code_review" => "unsupported" } })
    get progress_path
    expect(Nokogiri::HTML(response.body).at_css(".progress-level-evidence").text).to include("Requested level: not recorded")

    work.daily_exercise.update!(plan_notes: {})
    get progress_path
    expect(Nokogiri::HTML(response.body).at_css(".progress-level-evidence").text).to include("Requested level: not recorded")
  end

  [
    [ { "practice_adjustment" => "support" }, "extra wording support", "Format support: not recorded" ],
    [ { "support_mode" => "guided" }, "guided", "Reduced demand" ],
    [ { "support_mode" => "independent", "practice_adjustment" => "normal_retry" }, "without built-in guidance", "normal difficulty" ],
    [ {}, "Format support: not recorded", "Practice adjustment: not recorded" ]
  ].each do |stamps, *labels|
    it "shows the saved support stamps #{stamps.inspect}" do
      work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
      work.daily_exercise.problem_set.fetch("code_review").merge!(stamps)
      work.daily_exercise.save!
      get progress_path
      evidence = Nokogiri::HTML(response.body).at_css(".progress-level-evidence")
      expect(evidence.text).to include(*labels)
      expect(evidence.text).not_to include("Reduced demand") if stamps["practice_adjustment"] == "support"
    end
  end

  it "gives the standalone History links a full touch target" do
    reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    get progress_path
    link = Nokogiri::HTML(response.body).at_css(".progress-level-evidence a")
    expect(link.next_sibling.text).to include("Requested level")
    css = File.read(Rails.root.join("app/assets/stylesheets/pages/progress.css"))
    rule = css[/\.progress-level-evidence a \{([^}]+)\}/, 1]
    expect(rule).to include("display: flex", "min-height: 44px")
  end

  it "includes assessed Debugging work answered through frozen stages" do
    data = FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level", "support_mode" => "independent")
    exercise = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[debugging], problem_set: { "debugging" => data }, plan_notes: { "kind_rungs" => { "debugging" => "mid_level" } })
    work = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "debugging" => "" }, section_ratings: { "debugging" => "right_level" },
      debugging_stages: { "debugging" => [ { "answer" => "Investigate retry delivery of the charge event.", "frozen_at" => Time.current.iso8601 } ] },
      concept_tags: { "debugging" => data.fetch("concept") }, ai_review: { "debugging" => { "rating" => "solid" } })

    get progress_path
    evidence = Nokogiri::HTML(response.body).at_css(".progress-level-evidence")
    expect(evidence).to be_present
    expect(evidence.text).to include("Requested level: mid-level", "Recorded exercise level: mid-level")
    expect(evidence.css("a").map { |link| link["href"] }).to eq([ history_path(review: work.id) ])
    expect(evidence.text).not_to include("Investigate retry delivery")
  end

  it "omits unanswered work and keeps other learners' level history private" do
    work = reviewed_session(date: Date.current - 1, concept: "n_plus_one", rung: "senior")
    work.update!(answers: {})
    get progress_path
    expect(Nokogiri::HTML(response.body).css(".progress-level-evidence")).to be_empty

    other = create_user_with_key(email: "other@example.com")
    work.update!(user: other, answers: { "code_review" => "A reviewed answer." })
    get progress_path
    expect(Nokogiri::HTML(response.body).css(".progress-level-evidence")).to be_empty
  end

  describe "layout" do
    let(:page) do
      get progress_path
      Nokogiri::HTML(response.body)
    end

    it "puts the legend in a closed card disclosure, with the note outside it" do
      legend = page.at_css("details.card.progress-legend-card")

      expect(legend).to be_present
      expect(legend["open"]).to be_nil
      expect(legend.at_css("> summary").text.strip).to eq("How standings work")
      expect(legend.at_css(".progress-legend")).to be_present
      expect(page.at_css(".progress-note").ancestors("details")).to be_empty
    end

    it "gives a bucket a heading exactly when it holds more than one group, and wraps its groups" do
      buckets = page.css(".progress-buckets > section.progress-bucket")

      expect(buckets.size).to eq(ConceptBucket.slice_for("ruby_rails").size)
      buckets.each do |bucket|
        groups = bucket.css("details.progress-group")
        heading = bucket.ancestors("section.progress-family").any? ? "> h3" : "> h2"
        expect(bucket.at_css(heading).present?).to eq(bucket["class"].split.include?("progress-bucket-grouped"))
        expect(bucket.at_css(heading).present?).to eq(groups.size > 1)
        expect(bucket.css("> .progress-groups > details.progress-group").size).to eq(groups.size)
      end
    end

    it "shows the shared language bucket first, naming every family whose kinds bring up its concepts" do
      shared = page.css(".progress-shared > section.progress-bucket")
      families = ExerciseSection::Families.for_bucket("ruby_rails").map { |family| I18n.t("section_families.#{family}") }

      expect(shared.map { |bucket| bucket.at_css("> h2").text }).to eq([ I18n.t("learn.buckets.ruby_rails") ])
      expect(shared.first.at_css(".progress-families").text).to eq(I18n.t("progress.shared_families", families: families.to_sentence))
      expect(families).to include(I18n.t("section_families.code_review"), I18n.t("section_families.implementation"))
      expect(page.at_css(".progress-shared").ancestors("section.progress-family")).to be_empty
    end

    it "heads each family that owns a bucket once, in menu order, after the shared bucket" do
      headings = page.css("section.progress-family > h2").map(&:text)
      owned = ExerciseSection::Families::ALL.select do |family|
        ConceptBucket.slice_for("ruby_rails").any? { |bucket| ExerciseSection::Families.for_bucket(bucket) == [ family ] }
      end

      expect(headings).to eq(owned.map { |family| I18n.t("section_families.#{family}") })
      expect(headings).not_to include(I18n.t("section_families.code_review"))
      expect(page.css("section.progress-family .progress-families")).to be_empty
      page.css("section.progress-family").each { |family| expect(family.css(".progress-buckets > section.progress-bucket")).to be_present }
    end

    it "never skips a heading level" do
      levels = page.css("#main-content").first.css("h1, h2, h3, h4, h5, h6").map { |heading| heading.name[1].to_i }

      expect(levels.first).to eq(1)
      levels.each_cons(2) { |above, below| expect(below).to be <= above + 1 }
    end

    it "drops a grouped bucket's heading to h3 under the family that owns it" do
      allow(ExerciseSection::Families).to receive(:for_bucket).and_call_original
      allow(ExerciseSection::Families).to receive(:for_bucket).with("ruby_rails").and_return([ ExerciseSection::Families::IMPLEMENTATION ])
      implementation = page.css("section.progress-family").find { |family| family.at_css("> h2").text == I18n.t("section_families.implementation") }

      expect(page.at_css(".progress-shared")).to be_nil
      expect(implementation.at_css(".progress-bucket-grouped > h3").text).to eq(I18n.t("learn.buckets.ruby_rails"))
      expect(implementation.css("h2").size).to eq(1)
    end

    it "renders every group closed, and no longer borrows Learn's bucket class" do
      expect(page.css("details.progress-group").map { |group| group["open"] }).to all(be_nil)
      expect(page.css(".learn-bucket")).to be_empty
    end

    it "is a card page" do
      expect(page.at_css("#main-content .card-page.progress-page")).to be_present
    end
  end

  it "appears in the navigation" do
    get root_path

    expect(response.body).to include(progress_path)
  end
end
