require "rails_helper"

RSpec.describe "Dashboard feedback and review display", type: :request do
  include ActiveJob::TestHelper
  let(:user) { create_user_with_key }

  def base_problem_set
    {
      "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" },
      "pattern" => {
        "title" => "Service Objects", "why" => "Because", "question" => "When?",
        "reference" => { "tagline" => "T", "explanation" => "E",
                         "code_example" => "code", "senior_lens" => "S" }
      },
      "challenge" => { "title" => "Build", "question" => "Implement X", "starter_code" => "" }
    }
  end

  def create_exercise(problem_set: base_problem_set)
    DailyExercise.create!(user: user, date: Date.current,
                          problem_set: problem_set, generated_at: Time.current)
  end

  def create_response(exercise, submitted: true, ai_review: nil)
    DailyResponse.create!(
      user: user, daily_exercise: exercise, date: Date.current,
      answers: { "code_review" => "a" * 20, "pattern" => "b" * 20, "challenge" => "c" * 20 },
      submitted_at: submitted ? Time.current : nil,
      ai_review: ai_review
    )
  end

  def sample_review
    {
      "code_review" => {
        "rating" => "solid", "correct" => "Good catch on the missing index",
        "missed" => "Missed the race condition", "better_questions" => "What about locks?",
        "next_step" => "Read about advisory locks", "improved_code" => "improved_code_marker"
      },
      "pattern" => { "rating" => "developing", "correct" => "Right idea", "missed" => "",
                     "better_questions" => "", "next_step" => "", "improved_code" => "" },
      "challenge" => { "rating" => "strong", "correct" => "Clean", "missed" => "",
                       "better_questions" => "", "next_step" => "", "improved_code" => "" }
    }
  end

  before { login_as(user) }

  describe "review takeaway presentation" do
    let(:excerpt) { "A race condition can overwrite a newer value in `save.record`." }
    let(:reviewed) do
      create_response(create_exercise, ai_review: sample_review.deep_merge("code_review" => {
        "rating" => "developing", "rubric" => ReviewedSectionResults::RUBRIC_VERSION,
        "missed" => [ excerpt ], "essential_gaps" => [ 0 ]
      })).tap do |day|
        day.update!(answers: day.answers.except("challenge"))
      end
    end

    it "shows the same takeaway on Today and History without changing the stored response or asking a provider" do
      stub_env("REVIEW_TAKEAWAY" => "1")
      original = reviewed.attributes
      masteries = user.concept_masteries.order(:id).map(&:attributes)
      expect(AiService).not_to receive(:for)

      [ root_path, history_path ].each do |path|
        get path

        page = Nokogiri::HTML5(response.body)
        expect(page.css('link[href*="components/review_takeaway"]').size).to eq(1)
        blocks = page.css(".review-block")
        block = blocks.find { |item| item.at_css("h3").text.start_with?("Code review") }
        expect(block.at_css("h3 .review-rating").text).to eq("developing")
        expect(block.at_css(".review-takeaway")).to be_present
        expect(block.at_css(".review-takeaway strong").text).to eq("Main takeaway")
        expect(block.at_css(".review-takeaway p").text).to eq(excerpt.delete("`"))
        expect(block.at_css(".review-takeaway .gloss-term").text).to eq("race condition")
        expect(block.at_css(".review-takeaway code").text).to eq("save.record")
        expect(block.css("details.review-full").size).to eq(1)
        full = block.at_css("details.review-full")
        expect(full["open"]).to be_nil
        expect(full.at_css("summary").text.strip).to eq("Full review")
        expect(full.at_css("summary")["aria-label"]).to eq("Full review for Code review")
        expect(full.css(".review-points li").map(&:text)).to include(excerpt)
        expect(full.css("pre.snippet").text).to include("improved_code_marker")
        expect(full.at_css("[data-controller='review-alternates']")).to be_present
        expect(full.at_css(".follow-ups")).to be_nil
        expect(block.at_css(".follow-ups").parent).to eq(block)
        expect(blocks.reject { |item| item == block }).to all(satisfy { |other| other.css(".review-takeaway, details.review-full").empty? })
        expect(page.css(".review-ungraded").text).to include("Skipped")
      end

      expect(reviewed.reload.attributes).to eq(original)
      expect(reviewed.review_follow_ups).to be_empty
      expect(user.concept_masteries.reload.order(:id).map(&:attributes)).to eq(masteries)
    end

    it "retains the flat review for eligible data while the switch is off" do
      stub_env("REVIEW_TAKEAWAY" => nil)
      reviewed
      expect(ReviewTakeaway).not_to receive(:call)
      expect(AiService).not_to receive(:for)

      get root_path

      block = Nokogiri::HTML5(response.body).css("#ai-review .review-block").find { |item| item.at_css("h3").text.start_with?("Code review") }
      expect(block.css(".review-takeaway, details.review-full")).to be_empty
      expect(block.css(".review-points li").map(&:text)).to include(excerpt)
      expect(response.body).not_to include("components/review_takeaway")
    end
  end

  it "says when a section was left out today" do
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                          dropped_sections: [ "challenge" ],
                          problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } })
    get root_path
    expect(response.body).to include("left out today")
  end

  it "renders the rating widget at the end of the unsubmitted problem set" do
    create_exercise
    get root_path
    expect(response.body).to include('data-rating-for="code_review"')
    expect(response.body).to include('data-rating-for="pattern"')
    expect(response.body).to include('data-rating-for="challenge"')
    expect(response.body).to include('data-rating="too_easy"')
    expect(response.body).to include('data-rating="right_level"')
    expect(response.body).to include('data-rating="too_hard"')
  end

  it "disables Submit and asks for ratings on answered sections that have none" do
    exercise = create_exercise
    create_response(exercise, submitted: false)

    get root_path

    expect(Nokogiri::HTML(response.body).at_css("#submit-answers")["disabled"]).to be_present
    expect(response.body).to include('data-answer-form-submit-blocker-value="unrated"')
    expect(response.body).to match(/id="rating-nudge"(?![^>]*hidden)/)
    expect(response.body).to include("Rate each section you answered to finish up.")
  end

  it "disables Submit and asks for an answer when nothing is answered yet" do
    exercise = create_exercise
    create_response(exercise, submitted: false).update!(answers: {})

    get root_path

    expect(Nokogiri::HTML(response.body).at_css("#submit-answers")["disabled"]).to be_present
    expect(response.body).to include('data-answer-form-answered-sections-value="[]"')
    expect(response.body).to include("Answer at least one section to finish up.")
  end

  it "hands the refusal's sentence to the reload at every stale save site" do
    create_response(create_exercise, submitted: false)

    get root_path

    expect(response.body).to include('data-answer-form-stale-reloaded-value')

    source = Rails.root.join("app/javascript/controllers/answer_form_controller.js").read
    readiness = source[/  async confirmReadiness\(.*?(?=\n  cancelRecovery\()/m]
    expect(readiness).to match(/status === 409 && result\.data\?\.status === "manifest_changed"\) \{\s*this\.refreshAdditions\(\)/)
    expect(readiness).to match(/status === 409 \|\| result\.status === 404\) \{\s*this\.stopSavingBehindBanner\(\)\s*saveStatus\.report\("readiness", result\.message\)/)
    source = source.sub(readiness, "")
    carried = source.scan(/saveStatus\.carry\("answers",[^\n]*\n\s*(?:window\.location\.reload\(\)|return this\.reloadWhenOtherSavesLand\(\))/)
    delegated = source.scan(/if \((\w+)\.status === 409\) \{\s*(?:if \(this\.bannerTookStale\(\1\.data[^\n]*\n\s*)?return this\.leaveWhenOtherSavesLand\(\(\) => this\.reloadAfterSubmit\(\1, true\)/)
    retained = source.scan(/if \(result\.status === 409 && \["manifest_changed", "addition_busy"\]\.includes\(result\.data\?\.status\)\) \{([^}]+)\}/).flatten
    expect(retained.size).to eq(1)
    expect(retained.sole).to match(/this\.unlock\(\).*this\.refreshAdditions\(\).*saveStatus\.report\("submit", result\.message\).*return\s*\z/m)
    expect(retained.sole).not_to match(/reload|draft\.discard|leaveWhenOtherSavesLand/)
    expect(source.index(retained.sole)).to be < source.index("const stale = result.status === 409")
    expect(carried.length + delegated.length + retained.length).to eq(source.scan(/status === 409/).length)
    expect(carried).not_to be_empty
  end

  it "enables the submit button when the only answered section is rated" do
    exercise = create_exercise
    create_response(exercise, submitted: false).update!(
      answers: { "code_review" => "a" * 20, "pattern" => "", "challenge" => "" },
      section_ratings: { "code_review" => "right_level" }
    )

    get root_path

    expect(response.body).to match(/id="submit-answers"(?![^>]*disabled)/)
    expect(response.body).to match(/id="rating-nudge"[^>]*hidden/)
  end

  [ 1, 2, 3 ].each do |count|
    it "starts a rated #{count}-block Parsons day from completion rather than encoded length" do
      exercise = create_exercise(problem_set: {
        "code_review" => { "question" => "Find the bug", "snippet" => "code" },
        "parsons_problem" => { "blocks" => Array.new(count) { |i| "block #{i}" },
                               "display_order" => (0...count).to_a }
      })
      draft = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
        section_ratings: { "parsons_problem" => "right_level" })

      get root_path
      document = Nokogiri::HTML(response.body)
      expect(answer_form(document)["data-answer-form-answered-sections-value"]).to eq("[]")
      expect(answer_form(document)["data-answer-form-submit-blocker-value"]).to eq("unanswered")

      draft.update!(answers: { "parsons_problem" => "order:#{(0...count).to_a.join(',')}" })
      get root_path
      document = Nokogiri::HTML(response.body)
      expect(answer_form(document)["data-answer-form-answered-sections-value"]).to eq('["parsons_problem"]')
      expect(answer_form(document)["data-answer-form-submit-blocker-value"]).to eq("")
    end
  end

  it "enables the submit button and marks the active rating when the draft is already rated" do
    exercise = create_exercise
    create_response(exercise, submitted: false).update!(section_ratings: {
      "code_review" => "right_level", "pattern" => "right_level", "challenge" => "right_level"
    })

    get root_path

    expect(response.body).to match(/id="submit-answers"(?![^>]*disabled)/)
    expect(response.body).to match(/id="rating-nudge"[^>]*hidden/)
    expect(response.body).to include('data-rating-for="code_review" data-rating="right_level">Just right</button>')
  end

  it "keeps the submit button visible and disabled before anything is answered" do
    create_exercise

    get root_path

    expect(Nokogiri::HTML(response.body).at_css("#submit-answers")["disabled"]).to be_present
    expect(response.body).not_to match(/id="submit-row"[^>]*style="display:none"/)
  end

  it "keeps a ready draft disabled while an addition is pending" do
    exercise = create_exercise
    create_response(exercise, submitted: false).update!(answers: { "code_review" => "Load once." },
      section_ratings: { "code_review" => "right_level" })
    allow_any_instance_of(DailyExercise).to receive(:addition_pending?).and_return(true)

    get root_path

    expect(Nokogiri::HTML(response.body).at_css("#submit-answers")["disabled"]).to be_present
  end

  it "presents unsubmitted exercise headings without a numbered workload" do
    create_exercise

    get root_path

    headings = Nokogiri::HTML(response.body).css(".section-title").map { |heading| heading.text.strip }
    expect(headings).to include("Code Review", "Pattern of the Month: Service Objects")
    expect(headings).not_to include(match(/\A\d+ — /))
  end

  describe "the day's two columns" do
    def page_html = Nokogiri::HTML(response.body)

    it "puts the answer form in the main column and Submit, then the regenerate row, in the side column after it" do
      create_exercise
      get root_path

      day = page_html.at_css(".today-day[data-controller='answer-form']")
      expect(day.element_children.map { |child| child["class"] }).to eq(%w[today-main today-side])
      expect(day.at_css(".today-main #gym-form")).to be_present
      expect(day.css(".progress-sticky, #progress-label, #progress-fill")).to be_empty
      expect(day.at_css(".today-side").element_children.map { |child| child["class"] }).to eq([ "submit-row", "regenerate-row" ])
      expect(page_html.at_css("#gym-form #submit-row")).to be_nil
      expect(page_html.css(".regenerate-row").size).to eq(1)
    end

    it "binds the answer form's back-forward-cache restore and the banner's discard to its controller" do
      create_exercise
      get root_path

      expect(page_html.at_css(".today-day")["data-action"])
        .to eq("pageshow@window->answer-form#pageShow code-gym:discard-draft@window->answer-form#discardDraft code-gym:stale-practice@window->answer-form#stopSavingBehindBanner")
    end

    it "drives the review button on a submitted day with the loading-form controller" do
      create_response(create_exercise)
      get root_path

      review_form = page_html.at_css("form.review-form")
      expect(review_form["action"]).to eq(review_response_path(DailyResponse.last))
      expect(review_form["data-controller"].split).to include("loading-form")
    end

    it "keeps the side column on a submitted day, holding only the regenerate row" do
      create_response(create_exercise)
      get root_path

      day = page_html.at_css(".today-day")
      expect(day["data-controller"]).to be_nil
      expect(day.element_children.map { |child| child["class"] }).to eq(%w[today-main today-side])
      expect(day.at_css(".today-side").element_children.map { |child| child["class"] }).to eq([ "regenerate-row" ])
      expect(day.at_css(".today-main details.section")).to be_present
    end
  end

  it "always renders the answer form as a plain POST, even for a persisted draft" do
    exercise = create_exercise
    create_response(exercise, submitted: false)

    get root_path

    form_html = response.body[/<form[^>]*id="gym-form".*?<\/form>/m]
    expect(form_html).to be_present
    expect(form_html).to match(/method="post"/)
    expect(form_html).not_to include('name="_method"')
  end

  it "shows the day's rating as a read-only pill after submission" do
    create_response(create_exercise).update!(section_ratings: {
      "code_review" => "right_level", "pattern" => "right_level", "challenge" => "right_level"
    })
    get root_path
    expect(response.body).to include("Code review: just right")
    expect(response.body).to include("Pattern: just right")
    expect(response.body).to include("Challenge: just right")
    expect(response.body).not_to include('data-rating-for="code_review"')
  end

  it "keeps the review and its controls outside the folded sections on a submitted day" do
    create_response(create_exercise, ai_review: sample_review)
    get root_path
    reviewed = Nokogiri::HTML(response.body)

    user.daily_responses.sole.update!(ai_review: {}, reviewing_since: Time.current)
    get root_path
    reviewing = Nokogiri::HTML(response.body)

    expect(reviewed.at_css("#ai-review")).to be_present
    expect(reviewing.at_css(".review-in-progress, [data-controller~='generating']")).to be_present
    [ reviewed, reviewing ].each do |page|
      expect(page.css("details.section")).to be_present
      expect(page.css("details.section #ai-review, details.section .review-in-progress, details.section .review-failure, details.section form.review-form, details.section [data-controller~='generating']")).to be_empty
    end
  end

  it "shows next_step under Approach and next step on a submitted review" do
    create_response(create_exercise, ai_review: sample_review)

    get root_path

    expect(response.body).to include("<strong>Approach and next step:</strong> Read about advisory locks")
  end

  it "renders the review with the keys review_response actually returns" do
    create_response(create_exercise, ai_review: sample_review)
    get root_path
    review_text = Nokogiri::HTML(response.body).css(".review-block").text
    expect(review_text).to include("Good catch on the missing index")
    expect(review_text).to include("Missed the race condition")
    expect(review_text).to include("What about locks?")
    expect(review_text).to include("Read about advisory locks")
    expect(response.body).to include("improved_code_marker")
    expect(response.body).to include('class="review-rating">solid</span>')
  end

  it "gives the review the anchor ResponsesController#review redirects to" do
    create_response(create_exercise, ai_review: sample_review)
    get root_path
    expect(response.body).to include('id="ai-review"')
  end

  it "shows a calibration note when the self-rating was favorable but the AI rated that section beginner/developing" do
    resp = create_response(create_exercise, ai_review: sample_review)
    resp.update!(section_ratings: {
      "code_review" => "right_level", "pattern" => "right_level", "challenge" => "right_level"
    })
    # sample_review's "pattern" section is rated "developing" — the disagreement case
    get root_path
    expect(response.body).to include("You rated this")
    expect(response.body).to include("just right")
  end

  it "shows the calibration note exactly once, only for the section the AI rated poorly" do
    resp = create_response(create_exercise, ai_review: sample_review)
    resp.update!(section_ratings: {
      "code_review" => "right_level", "pattern" => "right_level", "challenge" => "right_level"
    })
    # code_review is "solid" and challenge is "strong" in sample_review — no note for those
    get root_path
    expect(response.body.scan("You rated this").size).to eq(1)
  end

  it "does not show the calibration note when the response was never self-rated" do
    create_response(create_exercise, ai_review: sample_review)
    get root_path
    expect(response.body).not_to include("You rated this")
  end

  [ "", "Approach:\nWhy:" ].each do |answer|
    it "hides skipped answer text and calibration for #{answer.inspect}" do
      exercise = create_exercise(problem_set: base_problem_set.deep_merge(
        "pattern" => { "answer_scaffold" => [ "Approach:", "Why:" ] }
      ))
      create_response(exercise, ai_review: sample_review).update!(
        answers: { "pattern" => answer }, section_ratings: { "pattern" => "right_level" }
      )

      get root_path

      expect(response.body).not_to include("You rated this")
      expect(Nokogiri::HTML(response.body).css(".answer-display").map(&:text)).to all(eq("(skipped)"))
    end
  end

  it "shows a short answer as an answer, with its grade and calibration note" do
    exercise = create_exercise(problem_set: base_problem_set.deep_merge("pattern" => { "answer_scaffold" => [ "Approach:", "Why:" ] }))
    create_response(exercise, ai_review: sample_review).update!(
      answers: { "pattern" => "add index" }, section_ratings: { "pattern" => "right_level" }
    )
    get root_path

    expect(response.body.scan("You rated this").size).to eq(1)
    expect(Nokogiri::HTML(response.body).css(".answer-display").map(&:text)).to include("add index")
    expect(Nokogiri::HTML(response.body).css(".review-rating").map(&:text)).to include("developing")
    expect(response.body).not_to include("Not counted as an answer.", "Not graded")
  end

  it "shows short submitted pseudocode as the answer" do
    exercise = create_exercise(problem_set: { "pseudocode_to_code" => { "question" => "Plan it" } })
    create_response(exercise).update!(answers: { "pseudocode_to_code" => "add index" })
    get root_path
    expect(Nokogiri::HTML(response.body).css(".answer-display").map(&:text)).to eq([ "add index" ])
    expect(response.body).not_to include("Not counted as an answer.")
  end

  [ 1, 2, 3 ].each do |count|
    it "replays an explicit #{count}-block Parsons answer" do
      blocks = Array.new(count) { |i| "block #{i}" }
      exercise = create_exercise(problem_set: { "parsons_problem" => { "blocks" => blocks } })
      create_response(exercise).update!(answers: { "parsons_problem" => "order:#{(0...count).to_a.join(',')}" })
      get root_path
      expect(Nokogiri::HTML(response.body).css(".parsons-list-readonly code").map(&:text)).to eq(blocks)
    end
  end

  it "replays valid blocks of an incomplete Parsons order without completed evidence or a rating obligation" do
    blocks = %w[first second third fourth fifth]
    exercise = create_exercise(problem_set: {
      "code_review" => { "question" => "Find the bug", "snippet" => "code" },
      "parsons_problem" => { "blocks" => blocks }
    })
    draft = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
      answers: { "code_review" => "A substantive answer to the code review.", "parsons_problem" => "order:0,1" },
      section_ratings: { "code_review" => "right_level" },
      concept_tags: { "code_review" => "n_plus_one", "parsons_problem" => "n_plus_one" })

    get root_path

    document = Nokogiri::HTML(response.body)
    expect(draft.answered_sections).to eq([ "code_review" ])
    expect(draft.answered_concept_tags).to eq("code_review" => "n_plus_one")
    expect(draft).to be_submittable
    expect(answer_form(document)["data-answer-form-answered-sections-value"]).to eq('["code_review"]')

    draft.update!(submitted_at: Time.current)
    get root_path

    replay = Nokogiri::HTML(response.body).at_css(".parsons-list-readonly")
    expect(replay.css("code").map(&:text)).to eq([ "first", "second", "(skipped)", "(skipped)", "(skipped)" ])
    expect(replay.css(".parsons-correct code").map(&:text)).to eq(blocks.first(2))
    kind = ExerciseSection::ParsonsProblem
    expect(kind.grade(kind.parse_order(draft.answer_for("parsons_problem")), blocks.size))
      .to eq(mismatches: blocks.size, rating: "beginner")
  end

  it "does not show the calibration note when self-rating is too_hard, even if a section was rated poorly" do
    resp = create_response(create_exercise, ai_review: sample_review)
    resp.update!(section_ratings: {
      "code_review" => "too_hard", "pattern" => "too_hard", "challenge" => "too_hard"
    })
    get root_path
    expect(response.body).not_to include("You rated this")
  end

  it "forbids the browser from replaying this page on a Back navigation" do
    create_exercise
    get root_path

    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  describe "teaching hints" do
    it "renders a locked hint before submission when a teaching_note exists" do
      ps = base_problem_set
      ps["code_review"]["teaching_note"] = "Count the queries per iteration"
      create_exercise(problem_set: ps)
      get root_path
      slot = Nokogiri::HTML5(response.body).at_css('.hint-slot[data-hint-for="code_review"]')
      expect(slot.at_css(".hint-locked")["hidden"]).to be_nil
      expect(slot.at_css(".hint-locked").text).to eq("Available after you attempt this section")
      expect(slot.xpath("./details")).to be_empty
      expect(slot.at_css("template").inner_html).to include("Count the queries per iteration")
    end

    it "renders the disclosure for a draft whose answer already counts" do
      ps = base_problem_set
      ps["code_review"]["teaching_note"] = "Count the queries per iteration"
      exercise = create_exercise(problem_set: ps)
      create_response(exercise, submitted: false)
      get root_path
      slot = Nokogiri::HTML5(response.body).at_css('.hint-slot[data-hint-for="code_review"]')
      expect(slot.at_css(".hint-locked")["hidden"]).not_to be_nil
      expect(slot.xpath("./details").first.at_css("summary").text).to include("Need a nudge?")
    end

    it "renders the hint unlocked after submission" do
      ps = base_problem_set
      ps["pattern"]["teaching_note"] = "Think about single responsibility"
      create_response(create_exercise(problem_set: ps))
      get root_path
      slot = Nokogiri::HTML5(response.body).at_css('.hint-slot[data-hint-for="pattern"]')
      expect(slot.xpath("./details").first.at_css(".hint-body").text).to include("Think about single responsibility")
      expect(slot.at_css(".hint-locked")["hidden"]).not_to be_nil
    end

    it "renders no hint markup for exercises without teaching notes" do
      create_exercise
      get root_path
      expect(response.body).not_to include("Need a nudge?")
    end
  end

  describe "duck thread toggle" do
    it "exposes its collapsed state and the body it controls, uniquely per section" do
      create_exercise
      get root_path

      %w[code_review pattern challenge].each do |field|
        expect(response.body).to include(
          %(aria-expanded="false" aria-controls="duck-body-#{field}")
        )
        expect(response.body).to include(%(id="duck-body-#{field}"))
      end
    end

    it "renders no duck thread toggle once the set is submitted" do
      create_response(create_exercise)
      get root_path
      expect(response.body).not_to include("aria-controls=\"duck-body-")
    end
  end

  describe "glossary tooltips (auto-hover against the full curated Glossary::TERMS list)" do
    it "wraps a curated term found in the code_review question with its definition" do
      ps = base_problem_set
      ps["code_review"]["question"] = "What does this closure capture?"
      create_exercise(problem_set: ps)
      get root_path
      expect(response.body).to include(
        %(<span class="gloss-term" data-definition="#{ERB::Util.html_escape(Glossary::TERMS['closure'])}" tabindex="0" role="button" aria-label="closure: #{ERB::Util.html_escape(Glossary::TERMS['closure'])}">closure</span>)
      )
    end

    it "wraps a curated term found in an architecture option" do
      ps = base_problem_set
      ps["architecture"] = {
        "title" => "Pick a store", "question" => "Which store fits best?",
        "options" => [ "Use memoization to cache results", "Recompute every time" ]
      }
      create_exercise(problem_set: ps)
      get root_path
      expect(response.body).to include(
        %(<span class="gloss-term" data-definition="#{ERB::Util.html_escape(Glossary::TERMS['memoization'])}" tabindex="0" role="button" aria-label="memoization: #{ERB::Util.html_escape(Glossary::TERMS['memoization'])}">memoization</span>)
      )
    end

    it "leaves a term not present in the curated glossary as plain text" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "Find the bug in this frobnicator widget.", "snippet" => "def a; end" },
        "pattern"     => { "title" => "Untitled Pattern", "why" => "Because", "question" => "When?" },
        "challenge"   => { "title" => "Build", "question" => "Implement X", "starter_code" => "" }
      })
      get root_path
      expect(response.body).not_to include('<span class="gloss-term"')
      expect(response.body).to include("frobnicator widget")
    end

    it "still wraps curated terms in the read-only submitted view" do
      ps = base_problem_set
      ps["pattern"]["why"] = "It avoids duck typing surprises."
      create_response(create_exercise(problem_set: ps))
      get root_path
      expect(response.body).to include(
        %(<span class="gloss-term" data-definition="#{ERB::Util.html_escape(Glossary::TERMS['duck typing'])}" tabindex="0" role="button" aria-label="duck typing: #{ERB::Util.html_escape(Glossary::TERMS['duck typing'])}">duck typing</span>)
      )
    end

    it "leaves a section's title unwrapped, in the form and once submitted, while its body text is still wrapped" do
      ps = base_problem_set
      ps["pattern"]["why"] = "Service objects keep controllers thin."
      exercise = create_exercise(problem_set: ps)

      get root_path
      summary = Nokogiri::HTML(response.body).at_css(%(details.section[data-section-fold="pattern"] > summary))
      expect(summary.text).to include("Service Objects")
      expect(summary.css(".gloss-term")).to be_empty
      expect(response.body).to include(%(<span class="gloss-term" data-definition="#{ERB::Util.html_escape(Glossary::TERMS['service object'])}"))
      expect(response.body).to include(">Service objects</span>")

      create_response(exercise)
      get root_path
      labels = Nokogiri::HTML(response.body).css("details.section > summary")
      expect(labels.map(&:text).join).to include("Service Objects")
      expect(labels.css(".gloss-term")).to be_empty
    end

    it "pins the set of terms the real glossary underlines in FakeService's day, which only a new key or form or a FakeService prose change moves" do
      create_exercise(problem_set: FakeService::EXERCISE_PROBLEM_SET.deep_dup)
      get root_path
      terms = Nokogiri::HTML5(response.body).css(".gloss-term").map(&:text).to_set

      expect(terms).to eq(Set["service object", "background job"])
    end

    describe "on a kind whose hidden answer is a gap (#564)" do
      let(:replica) { "A copy of a database that can lag behind the primary." }
      let(:prose) { "Read the replica first." }
      let(:gap_sections) do
        {
          "plan_review" => { "title" => "Plan", "scenario" => prose, "question" => prose, "plan_excerpt" => prose },
          "ambiguity_hunt" => { "title" => "Ask", "scenario" => prose, "question" => prose, "request" => prose,
                                "planted_ambiguities" => [ "Which replica is unstated" ] }
        }
      end

      def gap_day(kind)
        base_problem_set.deep_merge("pattern" => { "why" => prose }, kind => gap_sections.fetch(kind))
      end

      def gloss_terms_in(kind)
        Nokogiri::HTML5(response.body).css(%(details.section[data-section-fold="#{kind}"] .gloss-term)).map(&:text).uniq
      end

      before { stub_glossary("replica" => replica) }

      %w[plan_review ambiguity_hunt].each do |kind|
        it "underlines no term in #{kind} before submission, while the day's other kinds keep theirs" do
          create_exercise(problem_set: gap_day(kind))

          get root_path

          expect(gloss_terms_in(kind)).to be_empty
          expect(gloss_terms_in("pattern")).to eq([ "replica" ])
        end

        it "underlines #{kind}'s terms once the day is submitted" do
          create_response(create_exercise(problem_set: gap_day(kind)))

          get root_path

          expect(gloss_terms_in(kind)).to eq([ "replica" ])
        end
      end
    end

    describe "the concept on a kind whose concept is the category of its hidden gap" do
      let(:sections) do
        {
          "plan_review" => { "title" => "Plan", "question" => "What's wrong?", "plan_excerpt" => "Do it." },
          "ambiguity_hunt" => { "title" => "Ask", "question" => "What's unclear?", "request" => "Add a leaderboard.",
                                "planted_ambiguities" => [ "Tie-breaking is unstated" ] }
        }
      end

      { "plan_review" => "scope_creep", "ambiguity_hunt" => "unspecified_edge_cases" }.each do |kind, concept|
        context "on #{kind}" do
          let(:day) { base_problem_set.merge(kind => sections.fetch(kind).merge("concept" => concept)) }

          before do
            ConceptReference.create!(user: user, concept: concept, language: kind, tagline: "GAP-TAGLINE",
                                     explanation: "GAP-EXPLANATION", code_example: "c", senior_lens: "l")
          end

          it "names the concept nowhere before submission" do
            create_exercise(problem_set: day)

            get root_path

            expect(response.body).not_to include("GAP-TAGLINE", "GAP-EXPLANATION", concept.humanize)
          end

          it "shows the concept reference once the day is submitted" do
            create_response(create_exercise(problem_set: day))

            get root_path

            expect(response.body).to include("GAP-TAGLINE", concept.humanize)
          end

          it "keeps the featured marker and callout off before submission when the week features the concept" do
            submit_set_showing(user, concept, date: Date.current - 10, section: kind)
            create_exercise(problem_set: day)

            get root_path

            expect(response.body).not_to include(%(class="featured-marker"), %(class="featured-concept"))
          end

          it "shows the featured marker and callout once the day is submitted" do
            submit_set_showing(user, concept, date: Date.current - 10, section: kind)
            create_response(create_exercise(problem_set: day))

            get root_path

            expect(response.body).to include(%(class="featured-marker"), %(class="featured-concept"))
          end
        end
      end
    end

    it "renders an old exercise with a populated but now-unused glossary field without error" do
      ps = base_problem_set
      ps["code_review"]["glossary"] = [ { "term" => "closure", "definition" => "stale AI-generated definition" } ]
      create_exercise(problem_set: ps)

      expect { get root_path }.not_to raise_error
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("stale AI-generated definition")
    end
  end

  describe "glossary terms in the reference dropdown and the featured tagline" do
    let(:twice) { "A closure holds scope, and a closure outlives its frame." }

    def page
      get root_path
      Nokogiri::HTML5(response.body)
    end

    before do
      stub_glossary("closure" => "A function bundled with its surrounding variables.")
      ps = base_problem_set
      ps["code_review"]["concept"] = "n_plus_one"
      @exercise = create_exercise(problem_set: ps)
      @exercise.update!(language: "ruby_rails")
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails", tagline: twice, explanation: twice,
                               code_example: "closure = 1", senior_lens: twice)
      submit_set_showing(user, "n_plus_one", date: Date.current - 3)
      FeaturedConcept.for(user)
    end

    it "wraps each dropdown field once and leaves the code example alone" do
      doc = page
      body = doc.at_css("details.ref .ref-body")
      prose = body.css("> p")

      expect(body.at_css("pre.snippet")).to be_present
      expect(prose.map { |p| p.css(".gloss-term").size }).to eq([ 1, 1, 1 ])
      expect(body.css("pre.snippet .gloss-term")).to be_empty
      expect(doc.css("details.ref > summary .gloss-term")).to be_empty
    end

    it "wraps the featured tagline once the day is submitted and renders nothing for it before" do
      expect(page.css("p.featured-tagline")).to be_empty

      create_response(@exercise)

      expect(page.css("p.featured-tagline span.gloss-term").size).to eq(1)
    end

    it "puts no glossary term inside an interactive element on the dashboard" do
      create_response(@exercise)
      doc = page

      expect(doc.css(".gloss-term")).not_to be_empty
      expect(doc.css("a .gloss-term, button .gloss-term, summary .gloss-term, label .gloss-term, :not(body)[data-action*=click] .gloss-term")).to be_empty
    end
  end

  describe "glossary terms in an architecture section's inline reference" do
    let(:twice) { "A closure holds scope, and a closure outlives its frame." }

    def reference_body
      get root_path
      Nokogiri::HTML5(response.body).css("details.ref").find { |ref| ref.at_css("summary").text.include?("Datastore") }
    end

    before do
      stub_glossary("closure" => "A function bundled with its surrounding variables.")
      ps = base_problem_set.except("challenge")
      ps["architecture"] = {
        "title" => "Datastore", "question" => "Which approach?", "scenario" => "10x traffic",
        "reference" => { "tagline" => twice, "explanation" => twice, "tradeoffs" => [ twice, twice ], "senior_lens" => twice,
                         "diagram" => "flowchart TD\n  A[closure] --> B[API]" }
      }
      create_exercise(problem_set: ps)
      login_as(user)
    end

    it "wraps the first term in the tagline, explanation, each tradeoff and the senior lens" do
      ref = reference_body

      fields = [ ref.at_css(".ref-body p.ref-lead strong"), *ref.css(".ref-body p.ref-lead")[1..], *ref.css(".ref-body ul li"), ref.css(".ref-body > p").last ]
      expect(fields.map { |field| field.css(".gloss-term").size }).to eq([ 1, 1, 1, 1, 1 ])
      expect(ref.css("summary .gloss-term, .mermaid-diagram .gloss-term")).to be_empty
    end

    it "puts no glossary term inside an interactive element" do
      ref = reference_body

      expect(ref.css(".gloss-term")).not_to be_empty
      expect(ref.css("a .gloss-term, button .gloss-term, summary .gloss-term, label .gloss-term, :not(body)[data-action*=click] .gloss-term")).to be_empty
    end

    it "still renders a stored reference whose prose fields are not strings" do
      exercise = DailyExercise.last
      exercise.problem_set["architecture"]["reference"].merge!(
        "explanation" => [ "A queue absorbs bursts." ], "senior_lens" => 42, "tradeoffs" => [ "A closure helps.", { "odd" => 1 } ]
      )
      exercise.save!

      get root_path

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML5(response.body).text).to include("A queue absorbs bursts.", "A closure helps.")
    end

    it "still renders a stored reference whose tradeoffs is one string" do
      exercise = DailyExercise.last
      exercise.problem_set["architecture"]["reference"]["tradeoffs"] = "Queues add a hop."
      exercise.save!

      get root_path

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML5(response.body).text).to include("Queues add a hop.")
    end

    it "renders the architecture section without its reference when the stored reference is not a hash" do
      exercise = DailyExercise.last
      exercise.problem_set["architecture"]["reference"] = "a stray string"
      exercise.save!

      get root_path

      expect(response).to have_http_status(:ok)
      expect(reference_body).to be_nil
    end

    it "holds a Guided section's reference until the day is submitted, then shows it" do
      exercise = DailyExercise.last
      exercise.problem_set["architecture"]["support_mode"] = "guided"
      exercise.save!

      expect(reference_body).to be_nil

      create_response(exercise)

      expect(reference_body).to be_present
    end

    it "escapes markup in a wrapped reference field" do
      exercise = DailyExercise.last
      exercise.problem_set["architecture"]["reference"]["explanation"] = "Use <b>raw</b> closure"
      exercise.save!

      get root_path

      expect(response.body).to include("&lt;b&gt;raw&lt;/b&gt;")
      expect(response.body).not_to include("<b>raw</b>")
    end
  end

  describe "regenerate button" do
    it "shows a light confirm when there are no answers yet" do
      create_exercise
      get root_path
      expect(response.body).to include("Generate new set")
      expect(response.body).to include("Generate a new set for today?")
    end

    it "shows a strong warning once the user has draft or submitted answers" do
      create_response(create_exercise)
      get root_path
      expect(response.body).to include("erase your answers so far")
    end

    it "shows the strong warning once the user has rated a section, with no answer written" do
      exercise = create_exercise
      rated = DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {},
                                    section_ratings: { "code_review" => "right_level" })
      expect(rated.practice_started?).to be(true)

      get root_path
      expect(response.body).to include("erase your answers so far")
      expect(response.body).not_to include("Generate a new set for today?")
    end

    it "shows the already-regenerated message once capped, and hides the button" do
      exercise = create_exercise
      exercise.update!(regenerated_at: Time.current)
      get root_path
      expect(response.body).to include("You&#39;ve already generated a new set today.")
      expect(response.body).not_to include("Generate new set")
    end

    it "wires the loading-form contract with the confirm message" do
      create_exercise
      get root_path
      expect(response.body).to include('data-controller="loading-form"')
      expect(response.body).to include('data-loading-form-label-value="Generating…"')
      expect(response.body).to include("data-loading-form-confirm-message-value")
    end

    it "renders Generate new set and Start over disabled until their confirmation is loaded" do
      create_response(create_exercise)
      get root_path
      page = Nokogiri::HTML(response.body)
      [ "Generate new set", "Start over" ].each do |label|
        button = page.css("form[data-controller='loading-form'] button").find { |b| b.text.strip == label }
        expect(button["disabled"]).not_to be_nil, label
      end
    end
  end

  describe "review button label" do
    it "names the user's provider on the get-review button" do
      user = create_user_with_key(email: "gem@example.com")
      user.store_api_key("AIzaGem", provider: "gemini")
      user.save!
      login_as(user)

      exercise = DailyExercise.create!(
        user: user, date: Date.current,
        problem_set: base_problem_set,
        generated_at: Time.current
      )
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current,
        answers: { "code_review" => "An answer with plenty of substance" },
        submitted_at: Time.current
      )

      get root_path

      expect(response.body).to include("Get Gemini review")
      expect(response.body).not_to include("Get Claude review")
    end
  end

  describe "the nav" do
    it "shows no name field and no name" do
      user = create_user_with_key(email: "edit@example.com")
      login_as(user)

      get root_path

      expect(response.body).not_to include("name-editor")
      expect(response.body).not_to include("Editable")
    end
  end

  describe "brand title link" do
    it "links the brand title back to the dashboard when logged in" do
      login_as(create_user_with_key(email: "brand@example.com"))

      get root_path

      expect(response.body).to match(%r{<a class="brand" href="/"><img alt="Coding Gym" class="brand-mark"[^>]*src="/assets/brand-mark-[0-9a-f]+\.png" />})
    end

    it "keeps the brand's logo separately addressable from the wordmark, so CSS can hide either" do
      login_as(user)

      get root_path

      expect(response.body).to match(%r{<a class="brand" href="/"><img alt="Coding Gym" class="brand-mark"[^>]*/><span aria-hidden="true">Coding Gym</span></a>})
    end
  end

  describe "mobile section gutter" do
    it "keeps sections inset as cards on phones, inside Today's own phone gutter" do
      create_exercise
      get root_path

      layout = ViewStyles.rules(Rails.root.join("app/views/layouts/application.html.erb").read)
      expect(layout.select { |rule| rule.selectors.include?(".section") }.filter_map { |rule| rule.declaration("margin-inline") }).to be_empty
      expect(Nokogiri::HTML(response.body).css(".today-page .section")).to be_present
    end
  end

  describe "on-demand generation and the weekday guard" do
    around do |example|
      travel_to(anchor_date) { example.run }
    end

    context "on a weekday" do
      let(:anchor_date) { Date.new(2026, 7, 13) }

      it "auto-enqueues generation and shows the generating state" do
        expect {
          get root_path
        }.to have_enqueued_job(GenerateDailyExercisesJob).with(user_id: user.id)

        expect(response.body).to include("Generating your personalized exercise set")
        expect(response.body).to include('class="spinner"')
      end

      it "auto-enqueues a job of its own, at the default priority, while the user's scheduled job is still queued" do
        GenerateDailyExercisesJob.set(priority: JobPriority::SCHEDULED).perform_later(user_id: user.id, scheduled: true)

        expect { get root_path }.to have_enqueued_job(GenerateDailyExercisesJob).with(user_id: user.id).once
        expect(enqueued_jobs.last[:priority]).to be_nil
        expect(response.body).to include("Generating your personalized exercise set")
      end

      it "wraps the placeholder in the dashboard-content id, which the generating poll reloads into" do
        get root_path

        expect(response.body).to match(%r{<div id="dashboard-content">.*Generating your personalized exercise set.*</div>}m)
      end

      it "polls the status endpoint from the generating state" do
        get root_path

        expect(response.body).to include(dashboard_status_path)
      end

      it "announces the generating hint's updates from inside a live region" do
        get root_path

        hint = Nokogiri::HTML(response.body).at_css("#generating-hint")
      expect(hint["aria-live"]).to eq("polite")
      expect(hint["data-generating-target"]).to eq("hint")
      end
    end

    context "on a weekend" do
      let(:anchor_date) { Date.new(2026, 7, 18) }

      it "does not auto-enqueue generation and shows the weekend message instead" do
        expect {
          get root_path
        }.not_to have_enqueued_job(GenerateDailyExercisesJob)

        expect(response.body).to include("No exercises are generated automatically on weekends")
        expect(response.body).not_to match(/bug hunt/i)
        expect(response.body).to include("Generate today&#39;s set anyway")
      end

      it "wires the weekend generate button as a loading form" do
        get root_path
        expect(response.body).to include('data-controller="loading-form"')
        expect(response.body).to include('data-loading-form-label-value="Generating…"')
      end
    end

    context "when the user has paused automatic generation" do
      let(:anchor_date) { Date.new(2026, 7, 13) }

      before { user.update!(paused_generation_at: Time.current) }

      it "does not auto-enqueue generation on a weekday" do
        expect {
          get root_path
        }.not_to have_enqueued_job(GenerateDailyExercisesJob)

        expect(response.body).to include("Automatic generation is paused")
        expect(response.body).not_to include("Generating your personalized exercise set")
      end

      it "still offers an explicit generate button" do
        get root_path

        expect(response.body).to include("Generate today&#39;s set anyway")

        expect {
          post generate_path
        }.to have_enqueued_job(GenerateDailyExercisesJob).with(user_id: user.id)
      end

      it "shows the generating state after an explicit trigger rather than the paused message" do
        post generate_path
        get root_path

        expect(response.body).to include("Generating your personalized exercise set")
        expect(response.body).not_to include("Automatic generation is paused")
      end

      it "shows today's exercise when one already exists" do
        create_exercise

        get root_path

        expect(response.body).not_to include("Automatic generation is paused")
        expect(response.body).to include('data-rating-for="code_review"')
      end

      it "renders the set the resume brought forward instead of generating a new one" do
        held = DailyExercise.create!(user: user, date: Date.current - 3, generated_at: Time.current,
                                     problem_set: base_problem_set)
        user.update!(paused_generation_at: (Date.current - 3).in_time_zone(user.effective_time_zone) + 9.hours)

        user.resume_generation!

        expect {
          get root_path
        }.not_to have_enqueued_job(GenerateDailyExercisesJob)

        expect(held.reload.date).to eq(Date.current)
        expect(response.body).not_to include("Automatic generation is paused")
        expect(response.body).to include('data-rating-for="code_review"')
      end

      context "on a weekend" do
        let(:anchor_date) { Date.new(2026, 7, 18) }

        it "gives the weekend message, since the pause isn't why the day is empty" do
          expect {
            get root_path
          }.not_to have_enqueued_job(GenerateDailyExercisesJob)

          expect(response.body).to include("No exercises are generated automatically on weekends")
          expect(response.body).not_to include("Automatic generation is paused")
        end
      end
    end
  end

  describe "generation failure recovery" do
    around do |example|
      travel_to(Date.new(2026, 7, 13)) { example.run }
    end

    it "shows the failure message instead of the exercise when today's generation failed" do
      user.update!(last_generation_error_date: Date.current,
                   last_generation_error: "The AI provider is rate-limiting requests — try again shortly.")

      get root_path

      expect(response.body).to include("Couldn&#39;t generate today&#39;s exercises.")
      expect(response.body).to include("The AI provider is rate-limiting requests — try again shortly.")
    end

    it "does not re-enqueue a job when today's generation already failed" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "boom")

      expect {
        get root_path
      }.not_to have_enqueued_job(GenerateDailyExercisesJob)
    end

    it "shows the generating state instead of the stale failure once a retry is triggered" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "boom")

      expect {
        post generate_path
      }.to have_enqueued_job(GenerateDailyExercisesJob)

      get root_path

      expect(response.body).to include("Generating your personalized exercise set")
    end

    it "shows the exercise, not the stale failure, once generation succeeds after an earlier failure today" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "boom")
      DailyExercise.create!(user: user, date: Date.current,
                            problem_set: base_problem_set, generated_at: Time.current)

      get root_path

      expect(response.body).not_to include("Couldn&#39;t generate today&#39;s exercises.")
      expect(response.body).to include('data-rating-for="code_review"')
    end

    it "wires the failure state's Try again button to actually retrigger generation" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "boom")

      get root_path

      expect(response.body).to match(/<form[^>]*action="#{generate_path}"/)
      expect(response.body).to include(">Try again<")
      expect(response.body).to include('data-controller="loading-form"')
    end
  end

  describe "ConceptReference and scenario rendering" do
    let(:user) { create_user_with_key }
    before { login_as(user) }

    def exercise_with(concept:, scenario:)
      DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => concept, "scenario" => scenario },
          "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization",
                             "reference" => { "tagline" => "x", "explanation" => "y", "code_example" => "z", "senior_lens" => "w" } },
          "challenge"   => { "title" => "t", "question" => "q", "concept" => "service_objects" }
        }
      )
    end

    it "renders a concept-reference dropdown before submission when a reference is cached" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "Avoid the loop query", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to include("Reference — N plus one: how it works")
      expect(response.body).to include("Avoid the loop query")
    end

    it "auto-expands the dropdown on a concept's first-ever exposure" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "Avoid the loop query", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to match(/<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>\s*<summary>Reference — N plus one: how it works/)
    end

    it "keeps the dropdown collapsed on a repeat exposure to the same concept" do
      prior_exercise = DailyExercise.create!(user: user, date: Date.current - 1, language: "ruby_rails",
                                             problem_set: { "code_review" => {} }, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: prior_exercise, date: Date.current - 1,
                            answers: { "code_review" => "a" * 20 }, submitted_at: Time.current,
                            concept_tags: { "code_review" => "n_plus_one" })
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "Avoid the loop query", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to match(/<details class="ref" data-section-aid="reference">\s*<summary>Reference — N plus one: how it works/)
      expect(response.body).not_to include('<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>')
    end

    it "offers a different explanation from inside the dropdown, before submission" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      reference = ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                                           tagline: "Avoid the loop query", explanation: "e",
                                           code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to include("This didn&#39;t quite land — try a different explanation")
      expect(response.body).to include(%(data-concept-alternates-url-value="#{explain_differently_concept_reference_path(reference)}"))
    end

    it "renders that control as a non-submitting button, since it sits inside #gym-form" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "t", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to match(/<button type="button"[^>]*class="[^"]*explain-concept-differently/)
    end

    it "offers it in the read-only render too, since the reference is the same either way" do
      exercise = exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "a" * 20 }, submitted_at: Time.current)
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "t", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to include("This didn&#39;t quite land — try a different explanation")
    end

    it "renders the section scenario label" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")

      get root_path

      expect(response.body).to include("invoice processing workflow")
    end

    it "renders no dropdown for a concept with no cached reference" do
      exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")

      get root_path

      expect(response.body).not_to include("Reference — N plus one: how it works")
    end

    it "renders a section's concept-reference dropdown read-only after submission" do
      exercise = exercise_with(concept: "n_plus_one", scenario: "invoice processing workflow")
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "code_review" => "a" * 20 }, submitted_at: Time.current)
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails",
                               tagline: "Avoid the loop query", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to include("Reference — N plus one: how it works")
      expect(response.body).to include("Avoid the loop query")
      expect(response.body).not_to include('<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>')
    end

    it "renders a submitted architecture answer read-only" do
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
          "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization" },
          "architecture" => { "title" => "Datastore", "scenario" => "10x traffic", "question" => "Pick",
                              "options" => [ "Shard", "Cache" ], "concept" => "scaling_bottlenecks",
                              "reference" => { "tagline" => "t", "explanation" => "e",
                                               "tradeoffs" => [ "a", "b" ], "senior_lens" => "l" } }
        })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "architecture" => "I would shard because scale" }, submitted_at: Time.current)

      get root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("I would shard because scale")
      expect(response.body).to include("10x traffic")
    end

    it "renders the architecture third section with options, tradeoffs, and its concept dropdown" do
      DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one", "scenario" => "billing" },
          "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization",
                             "reference" => { "tagline" => "x", "explanation" => "y", "code_example" => "z", "senior_lens" => "w" } },
          "architecture" => { "title" => "Datastore choice", "scenario" => "10x traffic", "question" => "Pick an approach",
                              "options" => [ "Shard Postgres", "Add a cache" ], "concept" => "scaling_bottlenecks",
                              "reference" => { "tagline" => "Scale reads first", "explanation" => "e",
                                               "tradeoffs" => [ "cost vs latency", "complexity vs speed" ], "senior_lens" => "l" } }
        })
      ConceptReference.create!(user: user, concept: "scaling_bottlenecks", language: "architecture",
                               tagline: "Find the bottleneck", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path

      expect(response.body).to include("10x traffic")
      expect(response.body).to include("Shard Postgres")
      expect(response.body).to include("cost vs latency")
      expect(response.body).to include("name=\"response[answers][architecture]\"")
      expect(response.body).to include("Reference — Scaling bottlenecks: how it works")
      expect(response.body).not_to include("# Your implementation")
    end

    it "auto-expands the architecture section's dropdown on first exposure, but not once submitted" do
      exercise = DailyExercise.create!(
        user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one", "scenario" => "billing" },
          "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization",
                             "reference" => { "tagline" => "x", "explanation" => "y", "code_example" => "z", "senior_lens" => "w" } },
          "architecture" => { "title" => "Datastore choice", "scenario" => "10x traffic", "question" => "Pick an approach",
                              "options" => [ "Shard Postgres", "Add a cache" ], "concept" => "scaling_bottlenecks" }
        })
      ConceptReference.create!(user: user, concept: "scaling_bottlenecks", language: "architecture",
                               tagline: "Find the bottleneck", explanation: "e", code_example: "c", senior_lens: "l")

      get root_path
      expect(response.body).to match(/<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>\s*<summary>Reference — Scaling bottlenecks: how it works/)

      # No concept_tags, so first_exposure? stays true and any collapse comes from the view's `!submitted` guard.
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                            answers: { "architecture" => "a" * 20 }, submitted_at: Time.current)

      get root_path
      expect(response.body).to match(/<details class="ref" data-section-aid="reference">\s*<summary>Reference — Scaling bottlenecks: how it works/)
      expect(response.body).not_to include('<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>')
    end
  end

  describe "a Guided architecture section's own reference" do
    def architecture_section(mode)
      section = {
        "title" => "Receipt delivery", "scenario" => "Checkout must answer within 300 ms.", "question" => "Which approach?",
        "options" => [ "Send inline", "Send from a job" ], "concept" => "scaling_bottlenecks", "support_mode" => mode,
        "reference" => { "tagline" => "REFERENCE-TAGLINE-#{mode}", "explanation" => "REFERENCE-EXPLANATION-#{mode}",
                         "tradeoffs" => [ "REFERENCE-TRADEOFF-#{mode}" ], "senior_lens" => "REFERENCE-LENS-#{mode}" }
      }
      return section unless mode == "guided"

      section.merge("parts" => [ { "id" => "part_1", "prompt" => "What does the 300 ms rule rule out?" },
                                 { "id" => "part_2", "prompt" => "What does an hour-long outage require?" },
                                 { "id" => "synthesis", "prompt" => "Weigh the options against both constraints." } ])
    end

    def exercise_with(mode)
      problem_set = base_problem_set.except("challenge").merge("architecture" => architecture_section(mode))
      exercise = create_exercise(problem_set: problem_set)
      exercise.update!(language: "ruby_rails")
      ConceptReference.create!(user: user, concept: "scaling_bottlenecks", language: "architecture",
                               tagline: "Find the bottleneck", explanation: "e", code_example: "c", senior_lens: "l")
      exercise
    end

    def submit(exercise)
      section = exercise.problem_set["architecture"]
      answer = section["parts"] ? StructuredAnswer.encode({ "synthesis" => "A job that retries." }, section) : "A job that retries."
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "code_review" => "a" * 20, "pattern" => "b" * 20, "architecture" => answer })
    end

    def reference_text(mode) = %W[REFERENCE-TAGLINE-#{mode} REFERENCE-EXPLANATION-#{mode} REFERENCE-TRADEOFF-#{mode} REFERENCE-LENS-#{mode}]

    it "is not on the page before submission, and the concept reference starts closed" do
      exercise_with("guided")

      get root_path

      reference_text("guided").each { |text| expect(response.body).not_to include(text) }
      expect(response.body).not_to include("Reference — Receipt delivery: tradeoffs")
      expect(response.body).to match(/<details class="ref" data-section-aid="reference">\s*<summary>Reference — Scaling bottlenecks: how it works/)
    end

    it "shows once the day is submitted, on the dashboard and in History" do
      submit(exercise_with("guided"))

      [ root_path, history_path ].each do |path|
        get path
        expect(response.body).to include("Reference — Receipt delivery: tradeoffs", *reference_text("guided"))
      end
    end

    it "shows an Independent section's reference before submission and opens its concept reference, as before" do
      exercise_with("independent")

      get root_path

      expect(response.body).to include("Reference — Receipt delivery: tradeoffs", *reference_text("independent"))
      expect(response.body).to match(/<details class="ref" data-section-aid="reference" open data-section-aid-opened-by-page>\s*<summary>Reference — Scaling bottlenecks: how it works/)
    end
  end

  describe "fourth-slot rendering" do
    it "renders no fourth section at all when the exercise has neither fourth-slot key" do
      create_exercise(problem_set: base_problem_set)

      get root_path

      expect(Nokogiri::HTML(response.body).css("details.section").size).to eq(3)
    end

    it "renders a plan_review fourth section on the dashboard form" do
      create_exercise(problem_set: base_problem_set.merge(
        "plan_review" => {
          "title" => "Cache plan", "question" => "What's wrong?",
          "plan_excerpt" => "Cache for 300 seconds. Also add an admin cache-clear endpoint."
        }
      ))

      get root_path

      expect(Nokogiri::HTML(response.body).at_css('[data-section-fold="plan_review"] .section-title').text.strip).to eq("Plan Review: Cache plan")
      expect(response.body).to include(%(<div class="plan-excerpt">Cache for 300 seconds))
      expect(response.body).to include('data-rating-for="plan_review"')
    end

    it "renders the plan_review concept-reference dropdown from the plan_review bucket, not the exercise's language, once submitted" do
      exercise = create_exercise(problem_set: base_problem_set.merge(
        "plan_review" => {
          "title" => "Cache plan", "question" => "What's wrong?",
          "plan_excerpt" => "Cache for 300 seconds. Also add an admin cache-clear endpoint.",
          "concept" => "cache_invalidation"
        }
      ))
      ConceptReference.create!(user: user, concept: "cache_invalidation", language: "plan_review",
                               tagline: "Watch for stale reads", explanation: "e", code_example: "c", senior_lens: "l")
      create_response(exercise)

      get root_path

      expect(response.body).to include("Reference — Cache invalidation: how it works")
      expect(response.body).to include("Watch for stale reads")
    end

    it "renders an ambiguity_hunt fourth section on the dashboard form, never leaking planted_ambiguities" do
      create_exercise(problem_set: base_problem_set.merge(
        "ambiguity_hunt" => {
          "title" => "Leaderboard ask", "question" => "What's unclear?",
          "request" => "Add a leaderboard to the dashboard.",
          "planted_ambiguities" => [ "Which metric ranks users is unstated", "Tie-breaking is unstated" ]
        }
      ))

      get root_path

      expect(Nokogiri::HTML(response.body).at_css('[data-section-fold="ambiguity_hunt"] .section-title').text.strip).to eq("Ambiguity Hunt: Leaderboard ask")
      expect(response.body).to include(%(<div class="plan-excerpt">Add a leaderboard to the dashboard.))
      expect(response.body).not_to include("Which metric ranks users is unstated")
      expect(response.body).not_to include("Tie-breaking is unstated")
    end
  end

  describe "the difficulty note before an answer exists" do
    it "renders nowhere on the answer form, even for a response that somehow carries one" do
      exercise = create_exercise
      create_response(exercise, submitted: false, ai_review: {
        "code_review" => { "rating" => "solid",
                           "difficulty" => { "level" => "demanding", "reason" => "DIFFICULTY-SENTINEL-REASON" } }
      })

      get root_path

      expect(response.body).to include("Find the bug")
      expect(response.body).not_to include("DIFFICULTY-SENTINEL-REASON")
      expect(response.body).not_to include("This problem was rated")
      DailyResponse::DIFFICULTY_LEVELS.each { |level| expect(response.body).not_to include(level) }
    end

    it "does not exist yet on a freshly generated day" do
      create_exercise

      get root_path

      expect(response.body).not_to include("This problem was rated")
    end
  end

  it "highlights the unsubmitted form's code_review snippet on the server" do
    exercise = create_exercise
    create_response(exercise, submitted: false)

    get root_path

    expect(Nokogiri::HTML(response.body).css("pre.snippet code.highlight .code-line")).not_to be_empty
    expect(response.body).not_to include("data-hljs")
  end

  describe "parsons_problem third section" do
    # The page shows opaque tokens per block, so read the arrangement back through the server's mapping.
    def rendered_block_ids(body)
      exercise = DailyExercise.last
      ids = ExerciseSection::ParsonsProblem.token_ids(
        exercise: exercise, key: "parsons_problem",
        section_data: exercise.problem_set["parsons_problem"]
      )
      Nokogiri::HTML(body).css("[data-parsons-blocks] [data-block-id]").map { |block| ids[block["data-block-id"]] }
    end

    it "renders the reorder list and a hidden answer field when today's third section is parsons_problem" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      get root_path

      expect(response.body).to include("Parsons Problem: Sort names")
      expect(response.body).to include('data-field="parsons_problem"')
      expect(response.body).to include("data-parsons-blocks")
      expect(rendered_block_ids(response.body)).to eq([ 2, 0, 1 ])
    end

    it "re-encodes a saved draft order as tokens rather than positions, which would reveal the token mapping" do
      exercise = create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
                            answers: { "parsons_problem" => "order:1,2,0" })
      get root_path

      field = Nokogiri::HTML(response.body).at_css('textarea[data-field="parsons_problem"]')
      ids = ExerciseSection::ParsonsProblem.token_ids(
        exercise: exercise, key: "parsons_problem",
        section_data: exercise.problem_set["parsons_problem"]
      )

      expect(field.text).not_to include("order:1,2,0")
      expect(field.text.delete_prefix("order:").split(",").map { |token| ids[token] }).to eq([ 1, 2, 0 ])
      expect(rendered_block_ids(response.body)).to eq([ 1, 2, 0 ])
    end

    { 1 => true, 2 => false, 3 => false }.each do |count, shown|
      it "#{shown ? "shows" : "hides"} the Use this order button for #{count} block#{"s" unless count == 1}" do
        create_exercise(problem_set: {
          "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
          "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
          "parsons_problem" => {
            "title" => "Sort names", "question" => "Arrange these blocks",
            "blocks" => Array.new(count) { |i| "block #{i}" },
            "display_order" => (0...count).to_a.reverse, "concept" => "n_plus_one"
          }
        })
        get root_path

        expect(response.body.include?("data-parsons-confirm>Use this order")).to eq(shown)
      end
    end

    it "falls back to the stored order when display_order is missing, rather than rendering nothing" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ], "concept" => "n_plus_one"
        }
      })
      get root_path

      expect(rendered_block_ids(response.body)).to eq([ 0, 1, 2 ])
    end

    it "renders every block once when a tampered answer order was saved" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      DailyResponse.create!(user: user, daily_exercise: user.daily_exercises.last, date: Date.current,
                            answers: { "parsons_problem" => "order:0,0,0" })

      get root_path

      expect(rendered_block_ids(response.body)).to match_array([ 0, 1, 2 ])
    end

    it "renders the blocks without server-side move controls, since drag is the primary input" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      get root_path

      expect(response.body).to include("data-parsons-blocks")
      expect(response.body).not_to include(%(<div class="parsons-controls">))
    end

    it "mounts the parsons controller, which carries the touch delay and the stalled-CDN fallback" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      get root_path

      expect(response.body).to include(%(data-controller="parsons"))
      source = Rails.root.join("app/javascript/controllers/parsons_controller.js").read
      expect(source).to include("delayOnTouchOnly: true")
      expect(source).to include("DRAG_FALLBACK_MS")
    end

    it "makes each block focusable and advertises the reorder shortcut, since drag is pointer-only" do
      create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      get root_path

      blocks = response.body.scan(/<li class="parsons-block"[^>]*>/)
      expect(blocks.size).to eq(3)
      expect(blocks).to all(include('tabindex="0"'))
      expect(blocks).to all(include('aria-keyshortcuts="Control+ArrowUp Control+ArrowDown"'))
      expect(response.body).to include("Reorder with the arrow keys")
    end

    it "leaves the submitted read-only blocks unfocusable" do
      exercise = create_exercise(problem_set: {
        "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "P", "question" => "q", "why" => "w", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "title" => "Sort names", "question" => "Arrange these blocks",
          "blocks" => [ "def sorted(names)", "  names.sort", "end" ],
          "display_order" => [ 2, 0, 1 ], "concept" => "n_plus_one"
        }
      })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
                            answers: { "parsons_problem" => "0,1,2" }, submitted_at: Time.current)
      get root_path

      expect(response.body).to include("parsons-list-readonly")
      expect(response.body).not_to include('tabindex="0"')
    end
  end

  describe "streak display" do
    let(:wednesday) { Time.utc(2026, 7, 22, 12) }

    def submit_on(date)
      exercise = DailyExercise.create!(user: user, date: date,
                                       problem_set: base_problem_set, generated_at: Time.current)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: date,
                            answers: { "code_review" => "a" * 20 }, submitted_at: Time.current)
    end

    it "shows the streak in the header when positive" do
      travel_to(wednesday) do
        submit_on(Date.current)
        submit_on(Date.current - 1)

        get root_path

        expect(response.body).to include("🔥 2-day streak")
      end
    end

    it "omits the streak entirely at zero, after a missed weekday" do
      travel_to(wednesday) do
        submit_on(Date.current - 2)
        DailyExercise.create!(user: user, date: Date.current - 1,
                              problem_set: base_problem_set, generated_at: Time.current)

        get root_path

        expect(response.body).not_to include("🔥")
      end
    end
  end

  it "highlights submitted code blocks on the server even when unreviewed, with no browser highlighter" do
    exercise = create_exercise
    create_response(exercise, submitted: true)

    get root_path

    expect(Nokogiri::HTML(response.body).css("pre.snippet code.highlight .code-line")).not_to be_empty
    expect(response.body).not_to include("highlight.js")
  end

  describe "while a regeneration is in flight" do
    def claimed_exercise
      DailyExercise.create!(user: user, date: Date.current, generated_at: 1.hour.ago,
                            problem_set: { "code_review" => { "question" => "STALE-SET-MARKER" } },
                            regenerating_since: Time.current)
    end

    it "shows the spinner instead of the stale problem set" do
      claimed_exercise

      get root_path

      expect(response.body).to include("Generating your personalized exercise set")
      expect(response.body).not_to include("STALE-SET-MARKER")
    end

    it "polls today's set, not yesterday's claimed set, once 8am hands that set over to a new day" do
      travel_to(Time.zone.local(2026, 12, 15, 8, 1)) do
        login_as(user)
        DailyExercise.create!(user: user, date: Date.current - 1, generated_at: 1.day.ago,
                              problem_set: { "code_review" => { "question" => "STALE-SET-MARKER" } },
                              regenerating_since: 1.minute.ago)

        get root_path
        poller = Nokogiri::HTML(response.body).at_css("[data-controller='generating']")
        expect(poller["data-generating-url-value"]).to eq(dashboard_status_path)

        get poller["data-generating-url-value"]
        expect(JSON.parse(response.body)).to eq("status" => "pending")
      end
    end

    it "polls for the claimed set by id, so the answer follows that set past midnight" do
      exercise = claimed_exercise

      get root_path

      poller = Nokogiri::HTML(response.body).at_css("[data-controller='generating']")
      expect(poller["data-generating-url-value"]).to eq(dashboard_status_path(set: exercise.id))
    end

    it "reports pending rather than ready, though the row exists throughout" do
      claimed_exercise

      get dashboard_status_path

      expect(JSON.parse(response.body)["status"]).to eq("pending")
    end

    it "still reports pending seven minutes into a regeneration" do
      claimed_exercise.update!(regenerating_since: 7.minutes.ago)

      get dashboard_status_path

      expect(JSON.parse(response.body)["status"]).to eq("pending")
    end

    it "reports ready once the claim is released" do
      exercise = claimed_exercise
      exercise.update!(regenerating_since: nil)

      get dashboard_status_path

      expect(JSON.parse(response.body)["status"]).to eq("ready")
    end

    it "falls through to the normal dashboard when the claim is stale" do
      problem_set = {
        "code_review" => { "question" => "STALE-SET-MARKER", "snippet" => "def a; end" },
        "pattern" => {
          "title" => "Service Objects", "why" => "Because", "question" => "When?",
          "reference" => { "tagline" => "T", "explanation" => "E",
                           "code_example" => "code", "senior_lens" => "S" }
        },
        "challenge" => { "title" => "Build", "question" => "Implement X", "starter_code" => "" }
      }
      DailyExercise.create!(user: user, date: Date.current, generated_at: 1.hour.ago,
                            problem_set: problem_set,
                            regenerating_since: DailyExercise::REGENERATION_STALE_AFTER.ago - 1.minute)

      get root_path

      expect(response.body).to include("STALE-SET-MARKER")
      expect(response.body).not_to include("Generating your personalized exercise set")
    end
  end

  describe "after a failed regeneration" do
    it "keeps the existing set and explains what went wrong" do
      ps = base_problem_set.merge("code_review" => { "question" => "keep me", "snippet" => "def a; end" })
      DailyExercise.create!(user: user, date: Date.current, generated_at: 1.hour.ago,
                            problem_set: ps)
      user.update!(last_generation_error_date: Date.current,
                   last_generation_error: "The AI provider is rate-limiting requests — try again shortly.")

      get root_path

      expect(response.body).to include("keep me")
      expect(response.body).to include("The AI provider is rate-limiting requests")
    end

    it "does not show the banner for a failure recorded on an earlier day" do
      ps = base_problem_set.merge("code_review" => { "question" => "keep me", "snippet" => "def a; end" })
      DailyExercise.create!(user: user, date: Date.current, generated_at: 1.hour.ago,
                            problem_set: ps)
      user.update!(last_generation_error_date: Date.current - 1, last_generation_error: "yesterday's problem")

      get root_path

      expect(response.body).not_to include("yesterday's problem")
    end
  end

  describe "the generation poller" do
    include ActiveSupport::Testing::TimeHelpers

    it "keeps polling for longer than a generation is allowed to take" do
      travel_to Time.utc(2026, 8, 7, 12, 0, 0) do
        get root_path

        poller = Nokogiri::HTML(response.body).at_css("[data-controller~='generating']")
        attempts = poller["data-generating-max-attempts-value"].to_i
        interval = poller["data-generating-interval-value"].to_i / 1000.0

        expect(attempts).to be_positive
        expect(attempts * interval).to be > CallProfiles::GENERATION_READ_TIMEOUT
        expect(attempts * interval).to be > CallProfiles::JUDGED_GENERATION_BUDGET
        expect(attempts * interval).to be > User::GENERATION_STALE_AFTER.to_i
        expect(attempts * interval).to be > DailyExercise::REGENERATION_STALE_AFTER.to_i
      end
    end
  end

  describe "a grounded migration's current schema" do
    let(:schema) { %(create_table "push_subscriptions", force: :cascade do |t|\n  t.string "endpoint"\nend\n) }
    let(:label)  { I18n.t("sections.code_review.current_schema") }

    def exercise_with_schema
      ps = base_problem_set
      ps["code_review"]["current_schema"] = schema
      create_exercise(problem_set: ps)
    end

    it "renders collapsed beneath the snippet while the set is being answered" do
      exercise_with_schema
      login_as(user)

      get root_path

      snippet = Nokogiri::HTML(response.body).css("pre.snippet").first
      expect(code_block_text(snippet.at_css("code.highlight"))).to eq("def a; end")
      expect(snippet.next_element.matches?("details.ref")).to be(true)
      expect(snippet.next_element.at_css("summary").text).to eq(label)
      expect(code_block_text(snippet.next_element.at_css("code.highlight"))).to include(%(create_table "push_subscriptions"))
    end

    it "renders in the read-only view once the set is submitted" do
      create_response(exercise_with_schema)
      login_as(user)

      get root_path

      expect(response.body).to include("<summary>#{label}</summary>")
      schema = Nokogiri::HTML(response.body).css("details.ref code.highlight").map { |code| code_block_text(code) }
      expect(schema.join).to include(%(create_table "push_subscriptions"))
    end

    it "renders nothing for a day without one" do
      create_exercise
      login_as(user)

      get root_path

      expect(response.body).not_to include(label)
    end
  end

  describe "structure diagrams" do
    it "renders a collapsed disclosure and the mermaid module on an unsubmitted set" do
      ps = base_problem_set
      ps["code_review"]["diagram"] = "flowchart TD\n  A[Job] --> B[(DB)]"
      create_exercise(problem_set: ps)
      login_as(user)

      get root_path

      expect(response.body).to include('<details class="ref">')
      expect(response.body).to include("🗺️ Structure diagram")
      expect(response.body).to include("mermaid-diagram")
      expect(response.body).to include("flowchart TD")
      expect(response.body).to include("mermaid")
      source = Rails.root.join("app/javascript/controllers/mermaid_controller.js").read
      expect(diagrams_awaiting_mermaid(response.body)).not_to be_empty
      expect(source).to include('import("mermaid")')
      expect(Rails.application.importmap.packages["mermaid"].path).to start_with("https://cdn.jsdelivr.net/npm/mermaid@")
      expect(source).to match(/securityLevel:\s*["']strict["']/)

      expect(response.body).to include('data-owns-details="1"')
    end

    it "renders one script for several diagrams across sections, each in its own disclosure" do
      ps = base_problem_set
      ps["code_review"]["diagram"] = "flowchart TD\n  A[Job] --> B[(DB)]"
      ps["pattern"]["diagram"]     = "graph LR\n  A[Caller] --> B[Service]"
      ps["challenge"]["diagram"]   = "flowchart TD\n  A[Page] --> B[Count]"
      create_exercise(problem_set: ps)
      login_as(user)

      get root_path

      expect(response.body.scan("🗺️ Structure diagram").size).to eq(3)
      expect(response.body.scan('class="mermaid-diagram"').size).to eq(3)
      expect(response.body.scan(%(data-controller="glossary code-lines mermaid")).size).to eq(1)
    end

    it "renders no disclosure or script for a stored diagram MermaidSource refuses, as rows from before ingest checks can hold" do
      ps = base_problem_set
      ps["code_review"]["diagram"] = "sequenceDiagram\n  A->>B: hi"
      ps["pattern"]["diagram"]     = "%%{init: {'theme': 'base'}}%%\nflowchart TD\n  A --> B"
      create_exercise(problem_set: ps)
      login_as(user)

      get root_path

      expect(response.body).not_to include('class="mermaid-diagram"')
      expect(diagrams_awaiting_mermaid(response.body)).to be_empty
    end

    it "renders no disclosure, no container, and no script for an exercise generated before diagrams existed" do
      create_exercise(problem_set: base_problem_set)
      login_as(user)

      get root_path

      expect(response.body).not_to include('class="mermaid-diagram"')
      expect(response.body).not_to include("🗺️ Structure diagram")
    end

    it "still shows every section's diagram, each collapsed, on a submitted day, where the questions are still on screen" do
      ps = base_problem_set
      ps["code_review"]["diagram"] = "flowchart TD\n  A[Job] --> B[(DB)]"
      ps["pattern"]["diagram"]     = "graph LR\n  A[Caller] --> B[Service]"
      ps["challenge"]["diagram"]   = "flowchart TD\n  A[Page] --> B[Count]"
      create_response(create_exercise(problem_set: ps))
      login_as(user)

      get root_path

      expect(response.body).to include("✓ Submitted")
      expect(response.body).to include("graph LR")
      expect(response.body.scan("🗺️ Structure diagram").size).to eq(3)
      expect(response.body.scan('class="mermaid-diagram"').size).to eq(3)
      expect(response.body.scan(%(data-controller="glossary code-lines mermaid")).size).to eq(1)
    end

    it "renders collapsible code_review/pattern diagrams alongside architecture's non-collapsible one on the same page" do
      ps = base_problem_set.except("challenge")
      ps["code_review"]["diagram"] = "flowchart TD\n  A[Job] --> B[(DB)]"
      ps["pattern"]["diagram"]     = "graph LR\n  A[Caller] --> B[Service]"
      ps["architecture"] = {
        "title" => "Datastore", "question" => "Which approach?", "scenario" => "10x traffic",
        "reference" => { "tagline" => "t", "explanation" => "e", "tradeoffs" => [ "a" ], "senior_lens" => "s",
                         "diagram" => "flowchart TD\n  A[Client] --> B[API]" }
      }
      create_exercise(problem_set: ps)
      login_as(user)

      get root_path

      # Architecture's diagram is collapsible: false, so its tradeoffs summary is its only wrapper.
      expect(response.body.scan("🗺️ Structure diagram").size).to eq(2)
      expect(response.body.scan('class="mermaid-diagram"').size).to eq(3)
      expect(response.body.scan(%(data-controller="glossary code-lines mermaid")).size).to eq(1)
    end
  end

  describe "a submitted day with an unanswered section" do
    let(:difficulty) { { "level" => "demanding", "reason" => "The query hides behind an association." } }

    def create_unanswered_day(note: "")
      exercise = create_exercise
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current,
        answers: { "code_review" => "", "pattern" => note, "challenge" => "c" * 20 },
        submitted_at: Time.current,
        ai_review: {
          "code_review" => { "rating" => "solid", "missed" => [ "Blank missed point" ], "difficulty" => difficulty },
          "pattern" => { "rating" => "developing", "correct" => [ "Short correct point" ], "missed" => [ "Short missed point" ],
                         "difficulty" => difficulty },
          "challenge" => { "rating" => "strong", "missed" => [ "Answered missed point" ] }
        }
      )
    end

    def blocks
      Nokogiri::HTML(response.body).css(".review-block").to_h { |block| [ block["data-slot"], block ] }
    end

    it "labels a blank section Skipped with no badge, and grades a short answer" do
      create_unanswered_day(note: "<b>N+1")
      get root_path

      expect(blocks["1"].css(".review-ungraded").text).to eq("Skipped")
      expect(blocks["1"].css(".review-rating")).to be_empty
      expect(blocks["2"].css(".review-rating").text).to eq("developing")
      expect(blocks["2"].css(".review-ungraded")).to be_empty
      expect(blocks["3"].css(".review-rating").text).to eq("strong")
      expect(blocks["2"].text).to include("Short correct point")
      expect(response.body).not_to include("Not graded")
    end

    it "labels a scaffold-only section Skipped" do
      create_unanswered_day(note: "Approach:\nWhy:")
      DailyExercise.last.update!(problem_set: base_problem_set.deep_merge("pattern" => { "answer_scaffold" => [ "Approach:", "Why:" ] }))
      get root_path

      expect(blocks["2"].css(".review-ungraded").text).to eq("Skipped")
      expect(blocks["2"].css(".review-rating")).to be_empty
    end

    it "still shows the difficulty note on each unanswered section" do
      create_unanswered_day
      get root_path

      expect(blocks["1"].css(".difficulty-note").text).to include("The query hides behind an association.")
      expect(blocks["2"].css(".difficulty-note").text).to include("The query hides behind an association.")
    end

    {
      "a pick with no reason" => [ "pick:a\n", "Picked piece A" ],
      "a reason with no pick" => [ "\nlooks <i>slow", "looks <i>slow" ],
      "nothing" => [ "", "(skipped)" ]
    }.each do |name, (stored, shown)|
      it "shows #{name} on a design comparison" do
        exercise = create_exercise(problem_set: { "design_comparison" => { "title" => "D", "question" => "q" } })
        DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                              answers: { "design_comparison" => stored }, submitted_at: Time.current)
        get root_path

        expect(Nokogiri::HTML(response.body).css(".answer-display").text.strip).to eq(shown)
        expect(response.body).not_to include("Not counted as an answer.")
      end
    end

    it "shows the answer key under a reviewed design comparison answered with only a pick" do
      exercise = create_exercise(problem_set: { "design_comparison" => {
        "title" => "D", "question" => "q",
        "answer_key" => { "better" => "b", "deciding_fact" => "Monthly carriers", "principle" => "p", "why_other_fails" => "w" }
      } })
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                            answers: { "design_comparison" => "pick:a\n" },
                            ai_review: { "design_comparison" => { "rating" => "beginner", "missed" => [ "No reason" ] } })
      get root_path

      expect(Nokogiri::HTML(response.body).css(".comparison-key").text).to include("Monthly carriers")
      expect(Nokogiri::HTML(response.body).css(".review-rating").text).to eq("beginner")
    end

    it "heads the missed list for what a good answer covers, except on an answered section" do
      create_unanswered_day
      get root_path

      expect(blocks["1"].text).to include("What a good answer covers:")
      expect(blocks["2"].text).to include("What a good answer covers:")
      expect(blocks["3"].text).to include("What you missed:")
      expect(blocks["3"].text).not_to include("What a good answer covers")
    end

    it "shows a short answer escaped, and (skipped) for the blank one" do
      create_unanswered_day(note: "<b>N+1")
      get root_path

      answers = Nokogiri::HTML(response.body).css(".answer-display")
      expect(answers.map(&:text)).to include("(skipped)", "<b>N+1")
      expect(response.body).to include("&lt;b&gt;N+1")
      expect(response.body).not_to include("Not counted as an answer.")
    end
  end
end

RSpec.describe "Dashboard section folding", type: :request do
  let(:user) { create_user_with_key }

  before { login_as(user) }

  def exercise_with_sections
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, problem_set: {
      "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" },
      "pattern" => { "title" => "Service Objects", "why" => "Because", "question" => "When?" }
    })
  end

  it "renders every section open inside a disclosure whose summary carries the label" do
    exercise_with_sections
    get root_path

    body = response.body
    expect(body.scan(/<details class="section"[^>]*\bopen\b/).size).to eq(2)
    expect(body).to match(%r{<summary[^>]*><h2 class="section-title">\s*Code Review\s*</h2>}m)
    expect(body).to match(%r{data-status-for="code_review"})
  end

  it "shows a done marker and the self-rating for a section answered and rated" do
    exercise = exercise_with_sections
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current,
                          answers: { "code_review" => "a" * 20, "pattern" => "b" * 20 },
                          section_ratings: { "code_review" => "right_level" })
    get root_path

    expect(response.body).to match(%r{data-status-for="code_review"[^>]*>✓ just right<})
    expect(response.body).to match(%r{data-status-for="pattern"[^>]*>in progress<})
  end

  it "folds each submitted section so the review is what the page shows, with no status line" do
    exercise = exercise_with_sections
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
                          answers: { "code_review" => "a" * 20, "pattern" => "b" * 20 })
    get root_path

    sections = Nokogiri::HTML(response.body).css("details.section")
    expect(sections.map { |section| section["data-section-fold"] }).to eq(exercise.active_section_keys)
    expect(sections).to all(satisfy { |section| !section.key?("open") })
    expect(sections.map { |section| section.at_css("> summary > h2.section-title") }).to all(be_present)
    expect(sections.css(".section-status")).to be_empty
  end
end

RSpec.describe "Dashboard without the feedback box", type: :request do
  let(:user) { create_user_with_key }

  before { login_as(user) }

  it "renders the answer form with no free-text feedback field" do
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                          problem_set: { "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" } })
    get root_path

    expect(response.body).not_to include("feedback_text")
    expect(response.body).not_to include("Anything to adjust next time?")
  end
end

RSpec.describe "Dashboard while paused with an unfinished set", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create_user_with_key }
  let(:wednesday) { Time.utc(2026, 7, 22, 12) }

  before { login_as(user) }

  def problem_set
    { "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" } }
  end

  it "keeps showing the set left unfinished when the pause began, day after day, without generating" do
    travel_to(wednesday) do
      held = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, problem_set: problem_set)
      user.daily_responses.create!(daily_exercise: held, date: Date.current - 1, answers: { "code_review" => "half an answer here" })
      user.update!(paused_generation_at: (Date.current - 1).in_time_zone(user.effective_time_zone) + 9.hours)

      expect { get root_path }.not_to have_enqueued_job(GenerateDailyExercisesJob)

      expect(response.body).to include('data-rating-for="code_review"')
      expect(response.body).to include("half an answer here")
      expect(response.body).not_to include("Automatic generation is paused")
      expect(held.reload.date).to eq(Date.current)
    end
  end

  it "renders today's set when the carry-forward lost a race to another request" do
    travel_to(wednesday) do
      held = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, problem_set: problem_set)
      user.update!(paused_generation_at: (Date.current - 1).in_time_zone(user.effective_time_zone) + 9.hours)
      allow_any_instance_of(User).to receive(:carry_held_set_forward!) do
        held.update_columns(date: Date.current)
        nil
      end

      get root_path

      expect(response.body).to include('data-rating-for="code_review"')
      expect(response.body).not_to include("Automatic generation is paused")
    end
  end

  it "shows the paused message and generates nothing once that set is submitted" do
    travel_to(wednesday) do
      done = DailyExercise.create!(user: user, date: Date.current - 1, generated_at: Time.current, problem_set: problem_set)
      user.daily_responses.create!(daily_exercise: done, date: Date.current - 1, submitted_at: Time.current,
                                   answers: { "code_review" => "a" * 20 })
      user.update!(paused_generation_at: (Date.current - 1).in_time_zone(user.effective_time_zone) + 9.hours)

      expect { get root_path }.not_to have_enqueued_job(GenerateDailyExercisesJob)

      expect(response.body).to include("Automatic generation is paused")
      expect(done.reload.date).to eq(Date.current - 1)
    end
  end
end

RSpec.describe "Dashboard lines about what the plan did", type: :request do
  let(:user) { create_user_with_key }
  let(:coverage_line) { I18n.t("dashboard.coverage_added.gap") }
  let(:due_check_line) { I18n.t("dashboard.coverage_added.due_check") }
  let(:shared_line) { I18n.t("dashboard.shared_concept", sections: "Code Review and Design Comparison") }

  let(:comparison) do
    { "title" => "Where rates come from", "scenario" => "A carrier arrives monthly.", "question" => "Which fits?",
      "piece_a" => "class A\nend", "piece_b" => "class B\nend", "concept" => "n_plus_one",
      "answer_key" => { "better" => "b", "deciding_fact" => "f", "principle" => "p", "why_other_fails" => "w" } }
  end
  let(:code_review) { { "question" => "Find the bug", "snippet" => "def a; end", "concept" => "n_plus_one" } }
  let(:plan_review) { { "title" => "Plan", "plan_excerpt" => "Do it.", "question" => "Approve?", "concept" => "scope_creep" } }

  def exercise_with(sections, plan_notes:, dropped: [])
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                          problem_set: sections, plan_notes: plan_notes, dropped_sections: dropped)
  end

  before { login_as(user) }

  it "shows the gap line when the added kind is on the page" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison, "plan_review" => plan_review },
                  plan_notes: { "coverage" => "plan_review", "coverage_reason" => "gap" })

    get root_path

    expect(response.body).to include(CGI.escapeHTML(coverage_line))
    expect(response.body).not_to include(CGI.escapeHTML(due_check_line))
  end

  it "shows the due-check line, not the gap line, for a section added to host a check" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison, "plan_review" => plan_review },
                  plan_notes: { "coverage" => "plan_review", "coverage_reason" => "due_check" })

    get root_path

    expect(response.body).to include(CGI.escapeHTML(due_check_line))
    expect(response.body).not_to include(CGI.escapeHTML(coverage_line))
  end

  it "says nothing about coverage once the added section was dropped" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison },
                  plan_notes: { "coverage" => "plan_review", "coverage_reason" => "due_check" }, dropped: [ "plan_review" ])

    get root_path

    expect(response.body).not_to include(CGI.escapeHTML(due_check_line))
    expect(response.body).to include("left out today")
  end

  it "shows the shared-concept line when both fixed sections carry the planned concept" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison },
                  plan_notes: { "shared_concept" => "n_plus_one" })

    get root_path

    expect(response.body).to include(shared_line)
  end

  it "names only the pair in the shared-concept line on a day that also holds a chosen extra section" do
    pattern = { "question" => "Which pattern?", "concept" => "open_closed" }
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison, "pattern" => pattern },
                  plan_notes: { "shared_concept" => "n_plus_one", "daily_kinds" => %w[code_review design_comparison pattern] })

    get root_path

    expect(response.body).to include(shared_line)
  end

  it "says nothing about a shared concept the model placed in one section only" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison.merge("concept" => "open_closed") },
                  plan_notes: { "shared_concept" => "n_plus_one" })

    get root_path

    expect(response.body).not_to include(shared_line)
  end

  it "says nothing about a shared concept when one of its sections was dropped" do
    exercise_with({ "code_review" => code_review }, plan_notes: { "shared_concept" => "n_plus_one" },
                  dropped: [ "design_comparison" ])

    get root_path

    expect(response.body).not_to include(shared_line)
  end

  it "shows neither line on a day the plan recorded nothing" do
    exercise_with({ "code_review" => code_review, "design_comparison" => comparison }, plan_notes: {})

    get root_path

    expect(response.body).not_to include(CGI.escapeHTML(coverage_line))
    expect(response.body).not_to include(shared_line)
  end

  it "keeps both lines free of any reading of the engineer's standing" do
    expect([ coverage_line, due_check_line, shared_line ]).to all(satisfy { |line| line !~ /tier|reduced|struggl|trouble|score|\d/i })
    expect(I18n.t("dashboard.shared_concept", sections: "X")).not_to match(/\b(both|two)\b/i)
  end
end

RSpec.describe "Submitted dashboard workload", type: :request do
  let(:user) { create_user_with_key }

  before { login_as(user) }

  [ nil, 2, 4 ].each do |historical_size|
    it "renders a submitted historical set of #{historical_size.inspect} without forecasting future workload" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
        language: "ruby_rails", problem_set: { "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" } },
        plan_notes: historical_size ? { "size" => historical_size, "size_reason" => "gate" } : {})
      DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
        answers: { "code_review" => "An answered engineering exercise" },
        section_ratings: { "code_review" => "right_level" }, submitted_at: Time.current)
      expect(DailyPlan).not_to receive(:size_for)
      expect(CompetencyGate).not_to receive(:for)

      get root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("Your recent answers qualify you for a larger set.")
      expect(response.body).not_to include("Your next automatic set will have")
    end
  end
end
