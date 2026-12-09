require "rails_helper"

RSpec.describe "History", type: :request do
  let(:user) { create_user_with_key }

  def create_session_for(owner, date:, submitted: true, reviewed: false, rating: nil, concept_tags: {}, section_ratings: nil, legacy_rating: nil)
    exercise = DailyExercise.create!(
      user: owner, date: date,
      problem_set: {
        "code_review" => { "question" => "q-#{date}", "snippet" => "s" },
        "pattern" => { "title" => "Pat-#{date}", "question" => "pattern-q-#{date}" },
        "challenge" => { "question" => "challenge-q-#{date}" }
      },
      generated_at: Time.current
    )
    final_section_ratings = if section_ratings.present?
      section_ratings
    elsif rating.present? || legacy_rating.present?
      val = rating || legacy_rating
      { "code_review" => val, "pattern" => val, "challenge" => val }
    else
      {}
    end
    DailyResponse.create!(
      user: owner, daily_exercise: exercise, date: date,
      answers: { "code_review" => "Answer with plenty of substance" },
      submitted_at: submitted ? Time.current : nil,
      section_ratings: final_section_ratings,
      concept_tags: concept_tags,
      ai_review: reviewed ? { "code_review" => { "rating" => "solid", "correct" => "Spotted the issue on #{date}" } } : nil
    )
  end

  it "replays the proposed change and only public qualitative feedback for PR Review" do
    day = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    exercise = day.daily_exercise
    section = {
      "review_variant" => "pr_review", "scenario" => "Calculate each order total.",
      "question" => "Review the proposed change.", "requirements" => [ "Include every line item." ],
      "file_1_path" => "app/models/order.rb", "file_1_code" => "def total; 0; end", "file_1_changed_lines" => [ 1 ],
      "file_2_path" => "app/models/line_item.rb", "file_2_code" => "def price; 0; end", "file_2_changed_lines" => [],
      "answer_key" => { "case" => "flawed", "reason" => "private answer-key sentinel" }
    }
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => section))
    day.update!(ai_review: { "code_review" => {
      "rating" => "developing", "comprehension" => "You understood the caller.",
      "evidence" => "Use the returned total.", "disposition" => "A blocker remains.",
      "case" => "private classification sentinel"
    } })
    login_as(user)

    get history_path

    page = Nokogiri::HTML5(response.body)
    expect(page.at_css(".review-block h3").text).to include("PR Review")
    expect(page.at_css(".review-block").text).to include("Comprehension", "You understood the caller.",
      "Evidence", "Use the returned total.", "Disposition", "A blocker remains.")
    expect(page.text).to include("Calculate each order total.", "Include every line item.", "app/models/order.rb", "app/models/line_item.rb")
    expect(response.body).not_to include("private answer-key sentinel", "private classification sentinel")

    day.update!(ai_review: { "code_review" => { "ungradable" => true, "disposition" => "The requirement is ambiguous." } })
    get history_path

    review = Nokogiri::HTML5(response.body).at_css(".review-block")
    expect(review.at_css(".review-ungraded").text).to eq("Ungradable")
    expect(review.text).to include("The requirement is ambiguous.")
    expect(review.css(".review-rating")).to be_empty
  end

  it "replays ungradable feedback when the stored PR Review requirements are malformed" do
    day = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    exercise = day.daily_exercise
    section = exercise.problem_set.fetch("code_review").merge("review_variant" => "pr_review")
    day.update!(ai_review: { "code_review" => { "ungradable" => true, "evidence" => "The artifact could not support a grade." } })
    login_as(user)

    [ nil, "invalid requirements", { "not" => "an ordered list" } ].each do |requirements|
      exercise.update!(problem_set: exercise.problem_set.merge("code_review" => section.merge("requirements" => requirements)))
      get history_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("The artifact could not support a grade.")
      expect(response.body).not_to include("invalid requirements", "an ordered list")
    end
  end

  it "keeps the outer History folds while adding a separate closed full review to each eligible section" do
    stub_env("REVIEW_TAKEAWAY" => "1")
    [ 1.day.ago.to_date, 2.days.ago.to_date ].each do |date|
      day = create_session_for(user, date: date, reviewed: true)
      day.update!(ai_review: { "code_review" => {
        "rating" => "developing", "rubric" => ReviewedSectionResults::RUBRIC_VERSION,
        "missed" => [ "The query returns a stale value." ], "essential_gaps" => [ 0 ]
      } })
    end
    login_as(user)

    get history_path

    folds = Nokogiri::HTML5(response.body).css(".history-entry > details.review")
    expect(folds.map { |fold| fold.key?("open") }).to eq([ true, false ])
    expect(folds.map { |fold| fold.at_css("details.review-full").key?("open") }).to eq([ false, false ])
  end

  it "underlines glossary terms in the review's prose and its saved explanations, and escapes markup in them" do
    reviewed = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    reviewed.update!(
      ai_review: { "code_review" => {
        "rating" => "solid",
        "correct" => [ "You named the memoization." ],
        "missed" => [ "<b>Bold</b> plain words" ],
        "next_step" => "Read about eager loading.",
        "difficulty" => { "level" => DailyResponse::DIFFICULTY_LEVELS.first, "reason" => "It hinged on a race condition." }
      } },
      review_alternates: { "code_review" => [ "Think of a background job as a queue." ] }
    )

    login_as(user)
    get history_path

    review = Nokogiri::HTML(response.body).at_css(".review-block")
    expect(review.css(".review-points .gloss-term").map(&:text)).to include("memoization")
    expect(review.at_css("p.review-item .gloss-term").text).to eq("eager loading")
    expect(review.at_css(".difficulty-note .gloss-term").text).to eq("race condition")
    expect(review.at_css(".alternate-item .gloss-term").text).to eq("background job")
    expect(review.css(".review-points b")).to be_empty
    expect(review.text).to include("<b>Bold</b> plain words")
  end

  it "underlines a glossary term once per review field, even when several of its points repeat it" do
    reviewed = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    reviewed.update!(ai_review: { "code_review" => {
      "rating" => "solid",
      "missed" => [ "A race condition in the save.", "Another race condition in the update." ],
      "correct" => [ "You saw the race condition." ]
    } })

    login_as(user)
    get history_path

    review = Nokogiri::HTML(response.body).at_css(".review-block")
    terms_per_list = review.css(".review-points").map { |list| list.css(".gloss-term").map(&:text) }
    expect(terms_per_list).to all(eq([ "race condition" ]))
  end

  it "shows rewritten feedback and only quotes the original missed point in the objection disclosure" do
    reviewed = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    reviewed.update!(ai_review: { "code_review" => {
      "rating" => "solid", "missed" => [ "Rewritten miss." ], "correct" => [ "Rewritten strength." ],
      "graded_prose" => { "missed" => [ "ORIGINAL-MISS" ], "correct" => [ "ORIGINAL-STRENGTH" ] }
    } })

    login_as(user)
    get history_path

    page = Nokogiri::HTML5(response.body)
    expect(page.css(".review-block .review-points li").map(&:text)).to include("Rewritten miss.", "Rewritten strength.")
    form = page.at_css("#objections-#{reviewed.id}-code_review details:not([open]) > form")
    expect(form.css("label").map(&:text).map(&:squish)).to include("Point 1 ORIGINAL-MISS")
    expect(response.body).not_to include("ORIGINAL-STRENGTH")
    form.remove
    expect(page.to_html).not_to include("ORIGINAL-MISS")
  end

  it "lets each section of a past day fold on its own" do
    session = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)

    login_as(user)
    get history_path

    sections = Nokogiri::HTML5(response.body).css("details.answers details.section")
    expect(sections.map { |section| section["data-section-fold"] }).to eq(session.daily_exercise.active_section_keys)
    expect(sections).to all(satisfy { |section| section.key?("open") })
  end

  it "numbers each review block with its section's slot, so the heading takes that section's color" do
    reviewed = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
    reviewed.update!(ai_review: {
      "code_review" => { "rating" => "solid" }, "pattern" => { "rating" => "solid" }, "retired_kind" => { "rating" => "solid" }
    })
    keys = reviewed.daily_exercise.active_section_keys

    login_as(user)
    get history_path

    slots = Nokogiri::HTML5(response.body).css(".review-block").to_h { |block| [ block.at_css("h3").children.first.text, block["data-slot"] ] }
    expect(slots).to eq(
      "Code review" => (keys.index("code_review") + 1).to_s, "Pattern" => (keys.index("pattern") + 1).to_s, "Retired kind" => nil
    )
  end

  describe "parsons_problem third section, submitted" do
    it "renders the submitted order read-only, without the reorder controls" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
          "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
          "parsons_problem" => {
            "title" => "Sort names", "question" => "Arrange these blocks",
            "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
            "display_order" => [ 0, 1, 2 ], "concept" => "n_plus_one"
          }
        }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20, "pattern" => "x" * 20, "parsons_problem" => "order:0,1,2" },
        section_ratings: { "code_review" => "right_level", "pattern" => "right_level", "parsons_problem" => "right_level" }
      )
      login_as(user)
      get history_path

      expect(response.body).to include("Parsons Problem: Sort names")
      expect(response.body).not_to include("parsons-move-up")
      expect(response.body).to include("parsons-correct")
    end

    it "renders an out-of-range block id as skipped instead of an empty or wrapped block" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
          "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
          "parsons_problem" => {
            "title" => "Sort names", "question" => "Arrange these blocks",
            "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
            "display_order" => [ 0, 1, 2 ], "concept" => "n_plus_one"
          }
        }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20, "parsons_problem" => "order:-1,9,1" }
      )
      login_as(user)
      get history_path

      parsons_list = response.body[/<ol class="parsons-list parsons-list-readonly">.*?<\/ol>/m]
      expect(Nokogiri::HTML(parsons_list).text.scan("(skipped)").size).to eq(2)
      expect(Nokogiri::HTML(parsons_list).text).to include("names.sort")
    end
  end

  describe "fourth-slot rendering" do
    def create_exercise_with_fourth(fourth_key, fourth_section)
      DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current,
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s" },
          "pattern" => { "title" => "Pat", "question" => "pattern-q" },
          "challenge" => { "question" => "challenge-q" },
          fourth_key => fourth_section
        }
      )
    end

    it "renders a submitted plan_review fourth section with its label and answer" do
      exercise = create_exercise_with_fourth("plan_review", {
        "title" => "Cache plan", "question" => "What's wrong?",
        "plan_excerpt" => "Cache for 300 seconds. Also add an admin cache-clear endpoint."
      })
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20, "plan_review" => "This ignores cache invalidation on writes." }
      )

      login_as(user)
      get history_path

      expect(response.body).to include("4 — Plan Review")
      expect(response.body).to include("This ignores cache invalidation on writes.")
    end

    it "renders a submitted ambiguity_hunt fourth section, never leaking planted_ambiguities" do
      exercise = create_exercise_with_fourth("ambiguity_hunt", {
        "title" => "Leaderboard ask", "question" => "What's unclear?",
        "request" => "Add a leaderboard to the dashboard.",
        "planted_ambiguities" => [ "Which metric ranks users is unstated", "Tie-breaking is unstated" ]
      })
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
        answers: { "code_review" => "x" * 20, "ambiguity_hunt" => "Which metric ranks users, and how are ties broken?" }
      )

      login_as(user)
      get history_path

      expect(response.body).to include("4 — Ambiguity Hunt")
      expect(response.body).to include("Which metric ranks users, and how are ties broken?")
      expect(response.body).not_to include("Which metric ranks users is unstated")
      expect(response.body).not_to include("Tie-breaking is unstated")
    end
  end

  describe "GET /history" do
    it "requires login" do
      get history_path
      expect(response).to redirect_to(login_path)
    end

    it "never renders improved_code for the architecture section" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "architecture" => { "title" => "A", "question" => "arch-q" } }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "architecture" => "I'd shard because of the write volume" },
        submitted_at: Time.current,
        concept_tags: { "architecture" => "other" },
        ai_review: { "architecture" => { "rating" => "solid", "improved_code" => "arch_improved_marker" } }
      )

      login_as(user)
      get history_path

      expect(response.body).not_to include("arch_improved_marker")
    end

    def architecture_session(diagram:)
      reference = { "tagline" => "t", "explanation" => "e", "tradeoffs" => [ "a" ], "senior_lens" => "s" }
      reference["diagram"] = diagram unless diagram.nil?

      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "architecture" => {
          "title" => "Datastore", "question" => "Which approach?", "scenario" => "10x traffic",
          "reference" => reference
        } }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "architecture" => "I would shard because of write volume" },
        submitted_at: Time.current
      )
    end

    it "renders a collapsed disclosure and mounts the mermaid controller when a diagram is present" do
      architecture_session(diagram: "flowchart TD\n  A[Client] --> B[API]")
      login_as(user)
      get history_path

      # Architecture's diagram already sits inside its tradeoffs <details>, so it gets no nested disclosure.
      expect(response.body.scan('<details class="ref">').size).to eq(1)
      expect(response.body).not_to include("🗺️ Structure diagram")
      expect(response.body).to include("mermaid-diagram")
      expect(response.body).to include("flowchart TD")
      expect(response.body).to include(%(data-controller="glossary code-lines mermaid"))
      source = Rails.root.join("app/javascript/controllers/mermaid_controller.js").read
      expect(diagrams_awaiting_mermaid(response.body)).not_to be_empty
      expect(source).to include('import("mermaid")')
      expect(Rails.application.importmap.packages["mermaid"].path).to start_with("https://cdn.jsdelivr.net/npm/mermaid@")
      expect(source).to match(/securityLevel:\s*["']strict["']/)

      # Without data-owns-details, a failed render removes only the diagram div; the controller names the attribute.
      diagram_div = response.body[/<div class="mermaid-diagram"[^>]*>/]
      expect(diagram_div).to be_present
      expect(diagram_div).not_to include("data-owns-details")
    end

    it "renders no container when the diagram is an empty string" do
      architecture_session(diagram: "")
      login_as(user)
      get history_path

      # The .mermaid-diagram CSS rule is global, so assert on the container instead.
      expect(response.body).not_to include('<div class="mermaid-diagram"')
    end

    it "renders no container for an exercise generated before diagrams existed" do
      architecture_session(diagram: nil)
      login_as(user)
      get history_path

      expect(response.body).not_to include('<div class="mermaid-diagram"')
      expect(diagrams_awaiting_mermaid(response.body)).to be_empty
    end

    it "mounts the review controllers once per reviewed section and the mermaid module exactly once" do
      # The mermaid controller scans the whole page from <body>, so several entries share one mount.
      3.times { |i| create_session_for(user, date: (i + 5).days.ago.to_date, reviewed: true) }
      architecture_session(diagram: "flowchart TD\n  A[Client] --> B[API]")

      login_as(user)
      get history_path

      expect(response.body.scan('data-controller="follow-ups"').size).to eq(3)
      expect(response.body.scan(%(data-controller="glossary code-lines mermaid")).size).to eq(1)
    end

    it "renders improved_code for a visible pattern section" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s" },
          "pattern" => { "title" => "Pat", "question" => "pattern-q" },
          "challenge" => { "question" => "challenge-q" }
        }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "pattern" => "Extract a service object" },
        submitted_at: Time.current,
        concept_tags: { "pattern" => "other" },
        ai_review: { "pattern" => { "rating" => "solid", "improved_code" => "pattern_improved_marker" } }
      )

      login_as(user)
      get history_path

      expect(response.body).to include("pattern_improved_marker")
    end

    it "renders plan_review's improved_code as a labelled prose plan, not highlighted source" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s" },
          "pattern"     => { "title" => "Pat", "question" => "pattern-q" },
          "challenge"   => { "question" => "challenge-q" },
          "plan_review" => { "title" => "Plan", "question" => "plan-q", "plan_excerpt" => "the plan" }
        }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "plan_review" => "The migration step is a behavior change" },
        submitted_at: Time.current,
        concept_tags: { "plan_review" => "other" },
        ai_review: { "plan_review" => { "rating" => "solid", "improved_code" => "revised_plan_marker" } }
      )

      login_as(user)
      get history_path

      expect(response.body).to include("Revised plan")
      expect(response.body).to include(%(<div class="plan-excerpt" style="margin-top:.4rem">revised_plan_marker</div>))
      expect(Nokogiri::HTML(response.body).css("code.highlight").map(&:text).join).not_to include("revised_plan_marker")
    end

    it "lists only the current user's submitted responses, newest first" do
      other = create_user_with_key(email: "other@example.com")
      old   = create_session_for(user, date: 3.days.ago.to_date, reviewed: true, section_ratings: {}, legacy_rating: "too_hard")
      newer = create_session_for(user, date: 1.day.ago.to_date)
      create_session_for(user, date: Date.current, submitted: false)
      create_session_for(other, date: 2.days.ago.to_date)

      login_as(user)
      get history_path

      expect(response.body).to include(newer.date.strftime("%A, %B %-d, %Y"))
      expect(response.body).to include(old.date.strftime("%A, %B %-d, %Y"))
      expect(response.body).not_to include(Date.current.strftime("%A, %B %-d, %Y"))
      expect(response.body).not_to include(2.days.ago.to_date.strftime("%A, %B %-d, %Y"))
      expect(response.body.index(newer.date.strftime("%A, %B %-d, %Y")))
        .to be < response.body.index(old.date.strftime("%A, %B %-d, %Y"))
    end

    it "shows rating, concept tags, review content for reviewed entries, and a fallback otherwise" do
      create_session_for(user, date: 3.days.ago.to_date, reviewed: true, section_ratings: { "code_review" => "too_hard", "pattern" => "too_hard", "challenge" => "too_hard" },
                         concept_tags: { "code_review" => "n_plus_one" })
      create_session_for(user, date: 1.day.ago.to_date)

      login_as(user)
      get history_path

      expect(response.body).to include("Code review: too hard")
      expect(response.body).to include("Pattern: too hard")
      expect(response.body).to include("Challenge: too hard")
      expect(response.body).to include("N plus one")
      expect(response.body).to include("What you got right")
      expect(response.body).to include("Spotted the issue on #{3.days.ago.to_date}")
      expect(response.body).to include("No AI review requested.")
      expect(response.body).to include("1/3 sections")
    end

    it "renders a submitted entry's concept-reference dropdown read-only" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date,
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
          "pattern" => { "title" => "Pat", "question" => "pattern-q" },
          "challenge" => { "question" => "challenge-q" }
        },
        generated_at: Time.current
      )
      DailyResponse.create!(user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
                            answers: { "code_review" => "Answer with plenty of substance" },
                            submitted_at: Time.current)
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "Avoid the loop query", explanation: "e", code_example: "c", senior_lens: "l")

      login_as(user)
      get history_path

      expect(response.body).to include("Reference — N plus one: how it works")
      expect(response.body).not_to include('<details class="ref" open>')
    end

    it "gives every copy of one reference the same reference id to share a cap by" do
      reference = ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                                           tagline: "t", explanation: "e", code_example: "c", senior_lens: "l")
      [ 1, 2 ].each do |days_ago|
        exercise = DailyExercise.create!(
          user: user, date: days_ago.days.ago.to_date, generated_at: Time.current,
          problem_set: { "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" } }
        )
        DailyResponse.create!(user: user, daily_exercise: exercise, date: days_ago.days.ago.to_date,
                              answers: { "code_review" => "Answer with plenty of substance" },
                              submitted_at: Time.current)
      end

      login_as(user)
      get history_path

      expect(response.body.scan(%(data-concept-alternates-reference-id-value="#{reference.id}")).size).to eq(2)
      expect(response.body.scan(%(class="btn btn-ghost btn-sm explain-concept-differently")).size).to eq(2)
    end

    it "renders each entry's problems and the user's answers" do
      session = create_session_for(user, date: 1.day.ago.to_date)

      login_as(user)
      get history_path

      expect(response.body).to include("q-#{session.date}")
      expect(response.body).to include("Answer with plenty of substance")
      expect(response.body).to include("Problems &amp; answers")
    end

    it "anchors each entry by response id" do
      session = create_session_for(user, date: 1.day.ago.to_date)

      login_as(user)
      get history_path

      expect(response.body).to include(%(id="response-#{session.id}"))
    end

    it "folds every entry's problems and opens the newest entry's review" do
      create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      create_session_for(user, date: 3.days.ago.to_date, reviewed: true)

      login_as(user)
      get history_path

      expect(response.body.scan(/<details class="answers" open>/).size).to eq(0)
      expect(response.body.scan(/<details class="answers">/).size).to eq(2)
      expect(response.body.scan(/<details class="review" open>/).size).to eq(1)
    end

    it "renders an entry whose stored problem_set is missing sections, without breaking the page" do
      sparse = DailyExercise.create!(
        user: user, date: 5.days.ago.to_date, generated_at: Time.current,
        problem_set: { "code_review" => { "question" => "only-section", "snippet" => "s" } }
      )
      DailyResponse.create!(user: user, daily_exercise: sparse, date: 5.days.ago.to_date,
                            answers: { "code_review" => "Answer with plenty of substance" },
                            submitted_at: Time.current)
      intact = create_session_for(user, date: 1.day.ago.to_date)

      login_as(user)
      get history_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("only-section")
      expect(response.body).to include("q-#{intact.date}")
    end

    it "renders an array-shaped review field as a list, one item per point" do
      session = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      session.update!(ai_review: {
        "code_review" => {
          "rating"  => "solid",
          "missed"  => [ "The missing index on user_id", "No transaction around the writes" ]
        }
      })

      login_as(user)
      get history_path

      points = Nokogiri::HTML(response.body).css(".review-points li").map(&:text)
      expect(points).to include("The missing index on user_id", "No transaction around the writes")
    end

    it "renders a legacy string-shaped review field as a single-item list" do
      create_session_for(user, date: 2.days.ago.to_date, reviewed: true)

      login_as(user)
      get history_path

      expect(response.body).to include("<li>Spotted the issue on #{2.days.ago.to_date}</li>")
    end

    it "renders no self-explanation box on a reviewed entry" do
      create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      login_as(user)
      get history_path

      expect(response.body).not_to include("Break this fix into")
      expect(response.body).not_to include("self-explanation")
    end

    it "highlights code_review and improved_code in the exercise's language" do
      session = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      session.update!(ai_review: { "code_review" => { "rating" => "solid", "improved_code" => "User.includes(:posts)" } })

      login_as(user)
      get history_path

      blocks = Nokogiri::HTML(response.body).css("code.highlight")
      expect(blocks.size).to eq(2)
      improved = blocks.find { |block| code_block_text(block) == "User.includes(:posts)" }
      expect(improved.css(".no").map(&:text)).to eq([ "User" ])
      expect(improved.css(".ss").map(&:text)).to eq([ ":posts" ])
    end

    it "marks a javascript exercise's snippet as javascript, not ruby" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "javascript",
        problem_set: { "code_review" => { "question" => "q", "snippet" => "const x = 1;" } }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "code_review" => "an answer with real substance" }, submitted_at: Time.current
      )

      login_as(user)
      get history_path

      snippet = Nokogiri::HTML(response.body).at_css("code.highlight")
      expect(snippet.css(".kd").map(&:text)).to eq([ "const" ])
    end

    it "never marks an architecture concept reference's pseudocode example for highlighting" do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "architecture" => { "title" => "A", "question" => "arch-q", "concept" => "scaling_bottlenecks" } }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: 1.day.ago.to_date,
        answers: { "architecture" => "I would shard because of write volume" }, submitted_at: Time.current
      )
      ConceptReference.create!(user: user, concept: "scaling_bottlenecks", language: "architecture",
        tagline: "t", explanation: "e", code_example: "shard_by(:tenant_id)  # pseudocode", senior_lens: "s")

      login_as(user)
      get history_path

      pseudocode = Nokogiri::HTML(response.body).css("code.highlight").find { |code| code.text.include?("shard_by") }
      expect(code_block_text(pseudocode)).to eq("shard_by(:tenant_id)  # pseudocode")
      expect(pseudocode.css(".code-line span:not(.code-align-extra)")).to be_empty
    end

    it "mounts the code-lines controller exactly once across multiple reviewed entries" do
      3.times do |i|
        session = create_session_for(user, date: (i + 5).days.ago.to_date, reviewed: true)
        session.update!(ai_review: { "code_review" => { "rating" => "solid", "improved_code" => "improved" } })
      end

      login_as(user)
      get history_path

      expect(response.body.scan(%(data-controller="glossary code-lines mermaid")).size).to eq(1)
      expect(Rails.root.join("app/javascript/controllers/code_lines_controller.js").read).to include("WRAP_RATIO")
      expect(response.body).not_to include("highlight.js")
    end

    it "highlights a reviewed session with no improved_code in any section and still mounts code-lines" do
      session = create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      session.update!(ai_review: { "code_review" => { "rating" => "solid", "correct" => "Good job" } })

      login_as(user)
      get history_path

      expect(Nokogiri::HTML(response.body).css("code.highlight").size).to eq(1)
      expect(response.body).to include(%(data-controller="glossary code-lines mermaid"))
    end
  end

  describe "review summary label" do
    it "names the user's provider on the history review summary" do
      user.store_api_key("AIzaGem", provider: "gemini")
      user.save!
      login_as(user)
      create_session_for(user, date: Date.current, reviewed: true)

      get history_path

      expect(response.body).to include("Gemini&#39;s review")
      expect(response.body).not_to include("Claude&#39;s review")
    end
  end

  describe "mobile gutter" do
    it "keeps history entries inset as cards on phones, with no rule of its own for their nested sections" do
      login_as(user)
      create_session_for(user, date: Date.current)

      get history_path

      history_rules = ViewStyles.stylesheet_rules(Rails.root.join("app/assets/stylesheets/pages/history.css"))
      expect(history_rules.select { |rule| rule.selectors.include?(".history-entry") }.filter_map { |rule| rule.declaration("margin-inline") }).to be_empty
      expect(history_rules.select { |rule| rule.selectors.include?(".history-entry .section") }).to be_empty
    end
  end

  describe "the rail" do
    def page_html = Nokogiri::HTML(response.body)

    it "holds the title and the session count, with every entry beside it in the entries column" do
      create_session_for(user, date: 1.day.ago.to_date, reviewed: true)
      create_session_for(user, date: 2.days.ago.to_date)
      login_as(user)

      get history_path

      rail = page_html.at_css(".history-page > .history-rail")
      expect(rail.at_css("h1").text).to eq("History")
      expect(rail.text).to include("2 submitted sessions")
      expect(page_html.css(".history-page > .history-entries > .history-entry").size).to eq(2)
      expect(page_html.at_css("#main-content").ancestors(".container").first["class"]).to eq("container container-wide")
    end

    it "shows the page number in the rail and the pager when there is more than one page" do
      (1..11).each { |i| create_session_for(user, date: i.days.ago.to_date) }
      login_as(user)

      get history_path

      expect(page_html.at_css(".history-rail .history-rail-page").text).to eq("Page 1 of 2")
      expect(page_html.at_css(".history-rail .history-rail-page")["aria-hidden"]).to eq("true")
      expect(page_html.at_css(".history-entries > nav.pagination").text).to include("Page 1 of 2")
    end

    it "shows no page number in the rail when every session fits on one page" do
      create_session_for(user, date: 1.day.ago.to_date)
      login_as(user)

      get history_path

      expect(page_html.at_css(".history-rail-page")).to be_nil
    end

    it "puts the empty state in the entries column" do
      login_as(user)

      get history_path

      expect(page_html.at_css(".history-entries > .history-entry").text).to include("No submitted sessions yet")
    end
  end

  describe "pagination" do
    def create_sessions(count)
      (0...count).map { |i| create_session_for(user, date: (i + 1).days.ago.to_date) }
    end

    def formatted(session)
      session.date.strftime("%A, %B %-d, %Y")
    end

    def pagination_nav
      response.body[/<nav class="pagination".*?<\/nav>/m]
    end

    it "shows the ten newest sessions on page 1 and the eleventh on page 2" do
      sessions = create_sessions(11)
      login_as(user)

      get history_path
      expect(response.body).to include(formatted(sessions[0]))
      expect(response.body).to include(formatted(sessions[9]))
      expect(response.body).not_to include(formatted(sessions[10]))

      get history_path(page: 2)
      expect(response.body).to include(formatted(sessions[10]))
      expect(response.body).not_to include(formatted(sessions[0]))
    end

    it "reports the total session count on every page, not the page size" do
      create_sessions(11)
      login_as(user)

      get history_path
      expect(response.body).to include("11 submitted sessions")

      get history_path(page: 2)
      expect(response.body).to include("11 submitted sessions")
    end

    it "renders no nav when every session fits on one page" do
      create_sessions(10)
      login_as(user)

      get history_path

      expect(response.body).not_to include('class="pagination"')
    end

    it "links forward from the first page and back from the last" do
      create_sessions(11)
      login_as(user)

      get history_path
      expect(pagination_nav).to include("Page 1 of 2")
      expect(pagination_nav).to include(%(href="#{history_path(page: 2)}"))

      get history_path(page: 2)
      expect(pagination_nav).to include("Page 2 of 2")
      expect(pagination_nav).to include(%(href="#{history_path(page: 1)}"))
    end

    it "redirects an out-of-range page to the last real page" do
      create_sessions(11)
      login_as(user)

      get history_path(page: 99)

      expect(response).to redirect_to(history_path(page: 2))
    end

    it "redirects to the bare /history URL when the last page is page 1" do
      create_sessions(3)
      login_as(user)

      get history_path(page: 99)

      expect(response).to redirect_to(history_path)
    end

    it "serves page 1 for a non-numeric page rather than erroring" do
      sessions = create_sessions(11)
      login_as(user)

      get history_path(page: "abc")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(formatted(sessions[0]))
    end

    it "clamps zero and negative page numbers to page 1" do
      sessions = create_sessions(11)
      login_as(user)

      get history_path(page: 0)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(formatted(sessions[0]))

      get history_path(page: -1)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(formatted(sessions[0]))
    end

    it "auto-opens the newest entry's review on page 1 and nothing on later pages" do
      11.times { |i| create_session_for(user, date: (i + 1).days.ago.to_date, reviewed: true) }
      login_as(user)

      get history_path
      expect(response.body.scan(/<details class="review" open>/).size).to eq(1)

      get history_path(page: 2)
      expect(response.body.scan(/<details class="review" open>/).size).to eq(0)
    end

    it "still renders the empty state when the user has no sessions at all" do
      login_as(user)

      get history_path

      expect(response.body).to include("No submitted sessions yet.")
      expect(response.body).not_to include('class="pagination"')
    end
  end

  describe "concept reference lookups" do
    it "reads a repeated concept once for the page rather than once per section" do
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails", tagline: "t",
                               explanation: "e", code_example: "x", senior_lens: "s")
      10.times do |i|
        date = (i + 1).days.ago.to_date
        exercise = DailyExercise.create!(
          user: user, date: date, generated_at: Time.current,
          problem_set: {
            "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
            "pattern"     => { "title" => "P", "question" => "pq", "concept" => "n_plus_one" },
            "challenge"   => { "question" => "cq", "concept" => "n_plus_one" }
          }
        )
        DailyResponse.create!(
          user: user, daily_exercise: exercise, date: date, submitted_at: Time.current,
          answers: { "code_review" => "Answer with plenty of substance" }
        )
      end
      login_as(user)

      lookups = 0
      round_trips = 0
      instantiations = 0
      sql = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        next unless payload[:sql].include?('FROM "concept_references"')
        lookups += 1
        round_trips += 1 unless payload[:cached]
      end
      built = ActiveSupport::Notifications.subscribe("instantiation.active_record") do |*, payload|
        instantiations += payload[:record_count] if payload[:class_name] == "ConceptReference"
      end
      get history_path
      ActiveSupport::Notifications.unsubscribe(sql)
      ActiveSupport::Notifications.unsubscribe(built)

      expect(response.body).to include("N plus one")
      expect(lookups).to eq(1)
      expect(round_trips).to eq(1)
      expect(instantiations).to eq(1)
    end
  end

  describe "a submitted day with an unanswered section" do
    before do
      exercise = DailyExercise.create!(
        user: user, date: 1.day.ago.to_date, generated_at: Time.current,
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s" },
          "pattern" => { "title" => "Pat", "question" => "pq" },
          "challenge" => { "question" => "cq" }
        }
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: exercise.date,
        answers: { "code_review" => "", "pattern" => "<b>N+1", "challenge" => "c" * 20 },
        submitted_at: Time.current,
        ai_review: {
          "code_review" => { "rating" => "solid", "missed" => [ "Blank missed point" ] },
          "pattern" => { "rating" => "developing", "correct" => [ "Short correct point" ], "missed" => [ "Short missed point" ] },
          "challenge" => { "rating" => "strong", "missed" => [ "Answered missed point" ] }
        }
      )
      login_as(user)
      get history_path
    end

    it "labels the blank section Skipped with no badge, and grades the short answer" do
      blocks = Nokogiri::HTML(response.body).css(".review-block").to_h { |block| [ block["data-slot"], block ] }

      expect(blocks["1"].css(".review-ungraded").text).to eq("Skipped")
      expect(blocks["1"].css(".review-rating")).to be_empty
      expect(blocks["2"].css(".review-rating").text).to eq("developing")
      expect(blocks["2"].css(".review-ungraded")).to be_empty
      expect(blocks["1"].text).to include("What a good answer covers:")
      expect(blocks["2"].text).to include("What you missed:")
      expect(blocks["3"].text).to include("What you missed:")
      expect(response.body).not_to include("Not graded")
    end

    it "shows the short answer escaped" do
      expect(response.body).to include("&lt;b&gt;N+1")
      expect(response.body).not_to include("Not counted as an answer.")
    end

    it "shows (skipped) for the blank section" do
      expect(Nokogiri::HTML(response.body).css(".answer-display").map(&:text)).to include("(skipped)")
    end

    it "lists the correct points of a short section" do
      blocks = Nokogiri::HTML(response.body).css(".review-block").to_h { |block| [ block["data-slot"], block ] }
      expect(blocks["2"].text).to include("Short correct point")
    end
  end

  it "shows a design comparison pick with no reason in bold, as an answer" do
    exercise = DailyExercise.create!(user: user, date: 2.days.ago.to_date, generated_at: Time.current,
                                     problem_set: { "design_comparison" => { "title" => "D", "question" => "q" } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
                          answers: { "design_comparison" => "pick:a\n" }, submitted_at: Time.current)
    login_as(user)
    get history_path

    expect(Nokogiri::HTML(response.body).css(".answer-display strong").text).to eq("Picked piece A")
    expect(response.body).not_to include("Not counted as an answer.", "(skipped)")
  end
end
