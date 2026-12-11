require "rails_helper"

# Pins every field each kind renders in the answer form, the submitted state and history; kinds come from the registry.
RSpec.describe "section rendering", type: :request do
  let(:user) { create_user_with_key }

  # One distinctive marker per field. "SECRET" markers must never appear.
  PAYLOADS = {
    "code_review" => {
      "question" => "CR-QUESTION", "snippet" => "CR-SNIPPET", "scenario" => "CR-SCENARIO",
      "teaching_note" => "CR-HINT", "concept" => "n_plus_one",
      "answer_key" => { "issue" => "CR-SECRET-ISSUE", "why_it_matters" => "CR-SECRET-WHY", "fix" => "CR-SECRET-FIX" }
    },
    "pattern" => {
      "title" => "PAT-TITLE", "why" => "PAT-WHY", "question" => "PAT-QUESTION",
      "scenario" => "PAT-SCENARIO", "teaching_note" => "PAT-HINT", "concept" => "service_objects"
    },
    "challenge" => {
      "title" => "CH-TITLE", "question" => "CH-QUESTION", "starter_code" => "CH-STARTER",
      "scenario" => "CH-SCENARIO", "teaching_note" => "CH-HINT", "concept" => "idempotency"
    },
    "architecture" => {
      "title" => "ARCH-TITLE", "question" => "ARCH-QUESTION", "scenario" => "ARCH-SCENARIO",
      "options" => [ "ARCH-OPTION-ONE", "ARCH-OPTION-TWO" ],
      "reference" => {
        "tagline" => "ARCH-TAGLINE", "explanation" => "ARCH-EXPLANATION",
        "tradeoffs" => [ "ARCH-TRADEOFF" ], "senior_lens" => "ARCH-LENS", "diagram" => ""
      },
      "teaching_note" => "ARCH-HINT", "concept" => "service_boundaries"
    },
    "security_review" => {
      "title" => "SEC-TITLE", "question" => "SEC-QUESTION", "snippet" => "SEC-SNIPPET",
      "scenario" => "SEC-SCENARIO", "teaching_note" => "SEC-HINT", "concept" => "sql_injection_prevention",
      "answer_key" => { "vulnerability" => "SEC-SECRET-VULN", "exploit" => "SEC-SECRET-EXPLOIT", "mitigation" => "SEC-SECRET-FIX" }
    },
    "parsons_problem" => {
      "title" => "PB-TITLE", "question" => "PB-QUESTION", "scenario" => "PB-SCENARIO",
      "blocks" => [ "PB-BLOCK-ONE", "PB-BLOCK-TWO", "PB-BLOCK-THREE" ],
      "display_order" => [ 2, 0, 1 ],
      "teaching_note" => "PB-HINT", "concept" => "memoization"
    },
    "plan_review" => {
      "title" => "PR-TITLE", "question" => "PR-QUESTION", "scenario" => "PR-SCENARIO",
      "plan_excerpt" => "PR-EXCERPT", "teaching_note" => "PR-HINT", "concept" => "scope_creep",
      "answer_key" => { "flaws" => [ { "category" => "scope_creep", "flaw" => "PR-SECRET-FLAW", "pushback" => "PR-SECRET-PUSHBACK" } ] }
    },
    "ambiguity_hunt" => {
      "title" => "AH-TITLE", "question" => "AH-QUESTION", "scenario" => "AH-SCENARIO",
      "request" => "AH-REQUEST",
      "planted_ambiguities" => [ "AH-SECRET-ONE", "AH-SECRET-TWO" ],
      "teaching_note" => "AH-HINT", "concept" => "unspecified_edge_cases"
    },
    "pseudocode_to_code" => {
      "title" => "P2C-TITLE", "question" => "P2C-QUESTION", "scenario" => "P2C-SCENARIO",
      "problem_statement" => "P2C-PROBLEM",
      "teaching_note" => "P2C-HINT", "concept" => "unhandled_empty_input",
      "answer_key" => { "missable_requirements" => [ "P2C-SECRET-REQUIREMENT" ] }
    },
    "system_design" => {
      "title" => "SD-TITLE", "question" => "SD-QUESTION", "scenario" => "SD-SCENARIO",
      "functional_requirements" => [ "SD-REQUIREMENT-ONE", "SD-REQUIREMENT-TWO" ], "constraints" => [ "SD-CONSTRAINT-ONE", "SD-CONSTRAINT-TWO" ],
      "teaching_note" => "SD-HINT", "concept" => "state_ownership",
      "answer_key" => { "reference_design" => "SD-REVIEWED-REFERENCE", "key_decisions" => [ "SD-REVIEWED-DECISION" ] }
    },
    "debugging" => {
      "title" => "DBG-TITLE", "question" => "DBG-QUESTION", "scenario" => "DBG-SCENARIO", "symptom" => "DBG-SYMPTOM",
      "teaching_note" => "DBG-HINT", "concept" => "duplicate_side_effect",
      "answer_key" => { "stages" => [ { "evidence" => "DBG-REVIEWED-EVIDENCE", "prompt" => "DBG-REVIEWED-PROMPT" } ],
                        "causes" => [ "DBG-REVIEWED-CAUSE" ], "causal_chain" => [ "DBG-REVIEWED-CHAIN-ONE", "DBG-REVIEWED-CHAIN-TWO" ],
                        "alternatives" => [ "DBG-REVIEWED-ALTERNATIVE" ], "discriminating_observations" => [ "DBG-REVIEWED-OBSERVATION" ] }
    }
  }.freeze

  SLOT_LABELS = {
    "code_review"     => "1 — Code Review",
    "pattern"         => "2 — Pattern of the Month: PAT-TITLE",
    "challenge"       => "3 — Coding Challenge",
    "architecture"    => "3 — Architecture Decision: ARCH-TITLE",
    "security_review" => "3 — Security Review: SEC-TITLE",
    "parsons_problem" => "3 — Parsons Problem: PB-TITLE",
    "plan_review"     => "4 — Plan Review: PR-TITLE",
    "ambiguity_hunt"  => "4 — Ambiguity Hunt: AH-TITLE",
    "pseudocode_to_code" => "4 — Pseudocode to Code: P2C-TITLE",
    "system_design"   => "3 — Design from requirements: SD-TITLE",
    "debugging"       => "4 — Symptom-first debugging: DBG-TITLE"
  }.freeze

  # Read from the page's text, since a highlighted snippet puts each token in its own span.
  BODY_MARKERS = {
    "code_review"     => [ "CR-SNIPPET" ],
    "pattern"         => [ "PAT-WHY" ],
    "challenge"       => [ "CH-STARTER" ],
    "architecture"    => [ "ARCH-OPTION-ONE", "ARCH-OPTION-TWO", "ARCH-TAGLINE", "ARCH-TRADEOFF", "ARCH-LENS" ],
    "security_review" => [ "SEC-SNIPPET" ],
    "parsons_problem" => [ "PB-BLOCK-ONE", "PB-BLOCK-TWO", "PB-BLOCK-THREE" ],
    "plan_review"     => [ "PR-EXCERPT" ],
    "ambiguity_hunt"  => [ "AH-REQUEST" ],
    "pseudocode_to_code" => [ "P2C-PROBLEM" ],
    "system_design"   => [ "SD-REQUIREMENT-ONE", "SD-REQUIREMENT-TWO", "SD-CONSTRAINT-ONE", "SD-CONSTRAINT-TWO" ],
    "debugging"       => [ "DBG-SYMPTOM" ]
  }.freeze

  ANSWER_KEY_MARKERS = %w[
    AH-SECRET-ONE AH-SECRET-TWO CR-SECRET-ISSUE CR-SECRET-WHY CR-SECRET-FIX SEC-SECRET-VULN SEC-SECRET-EXPLOIT SEC-SECRET-FIX
    PR-SECRET-FLAW PR-SECRET-PUSHBACK P2C-SECRET-REQUIREMENT
  ].freeze

  REVIEWED_ONLY_MARKERS = %w[
    SD-REVIEWED-REFERENCE SD-REVIEWED-DECISION DBG-REVIEWED-EVIDENCE DBG-REVIEWED-PROMPT DBG-REVIEWED-CAUSE
    DBG-REVIEWED-CHAIN-ONE DBG-REVIEWED-ALTERNATIVE DBG-REVIEWED-OBSERVATION
  ].freeze

  # The read-only render replays blocks in the stored order, so assert on the blocks, not the answer string.
  PARSONS_ANSWER = "order:0,2,1".freeze

  def page_text
    Nokogiri::HTML(response.body).text
  end

  def answer_for(key)
    key == "parsons_problem" ? PARSONS_ANSWER : "ANSWER-#{key.upcase}"
  end

  def submitted_answer_markers(key)
    return [ "parsons-correct", "parsons-misplaced" ] if key == "parsons_problem"

    [ answer_for(key) ]
  end

  def exercise_for(third, fourth)
    keys = [ "code_review", "pattern", third.to_s, fourth.to_s ]
    DailyExercise.create!(
      user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: keys.index_with { |key| PAYLOADS.fetch(key) }
    )
  end

  def submit!(exercise)
    DailyResponse.create!(
      user: user, daily_exercise: exercise, date: Date.current,
      submitted_at: Time.current,
      answers: exercise.active_section_keys.index_with { |key| answer_for(key) }
    )
  end

  before { login_as(user) }

  ExerciseSection.thirds.map { |kind| kind.key.to_sym }.each do |third|
    ExerciseSection.fourths.map { |kind| kind.key.to_sym }.each do |fourth|
      context "#{third} + #{fourth}" do
        let(:exercise) { exercise_for(third, fourth) }
        let(:keys)     { exercise.active_section_keys }

        it "presents exactly the four rolled sections" do
          expect(keys).to eq([ "code_review", "pattern", third.to_s, fourth.to_s ])
        end

        describe "the dashboard answer form" do
          before { exercise and get root_path }

          it "renders each section's label, scenario, question, and body" do
            keys.each do |key|
              expect(Nokogiri::HTML(response.body).at_css(%([data-section-fold="#{key}"] .section-title)).text.strip)
                .to eq(SLOT_LABELS.fetch(key).sub(/\A\d+ — /, ""))
              expect(response.body).to include(PAYLOADS.fetch(key)["question"])
              expect(response.body).to include(PAYLOADS.fetch(key)["scenario"])
              BODY_MARKERS.fetch(key).each { |marker| expect(page_text).to include(marker) }
            end
          end

          it "renders each section's answer input, rating row, hint, and duck thread" do
            keys.each do |key|
              expect(response.body).to include(%(name="response[answers][#{key}]"))
              expect(response.body).to include(%(data-rating-for="#{key}"))
              expect(response.body).to include(%(data-hint-for="#{key}"))
              expect(response.body).to include(%(data-duck-thread-section-value="#{key}"))
              expect(response.body).to include(PAYLOADS.fetch(key)["teaching_note"])
            end
          end

          it "renders every section without a completion quota" do
            document = Nokogiri::HTML(response.body)
            expect(document.css("details[data-section-fold]").map { |section| section["data-section-fold"] }).to eq(keys)
            expect(document.css(".progress-sticky, #progress-label, #progress-fill")).to be_empty
            expect(document.at_css("#submit-answers")["disabled"]).to be_present
          end
        end

        describe "the dashboard's submitted state" do
          before { submit!(exercise) and get root_path }

          it "renders each section's label, question, body, and stored answer" do
            keys.each do |key|
              expect(response.body).to include(SLOT_LABELS.fetch(key))
              expect(response.body).to include(PAYLOADS.fetch(key)["question"])
              BODY_MARKERS.fetch(key).each { |marker| expect(page_text).to include(marker) }
              submitted_answer_markers(key).each { |marker| expect(response.body).to include(marker) }
            end
          end

          it "offers no answer input, rating row, or duck thread" do
            keys.each do |key|
              expect(response.body).not_to include(%(name="response[answers][#{key}]"))
              expect(response.body).not_to include(%(data-rating-for="#{key}"))
              expect(response.body).not_to include(%(data-duck-thread-section-value="#{key}"))
            end
          end
        end

        describe "a history entry" do
          before { submit!(exercise) and get history_path }

          it "renders each section's label, question, body, and stored answer" do
            keys.each do |key|
              expect(response.body).to include(SLOT_LABELS.fetch(key))
              expect(response.body).to include(PAYLOADS.fetch(key)["question"])
              BODY_MARKERS.fetch(key).each { |marker| expect(page_text).to include(marker) }
              submitted_answer_markers(key).each { |marker| expect(response.body).to include(marker) }
            end
          end
        end

        # The planted list is grading data and must not reach any render; see ExerciseSection.all_answer_key_fields.
        it "never renders the answer key, in any of the renders, the reviewed one included" do
          reviewed = lambda do
            exercise.daily_response.update!(ai_review: exercise.active_section_keys.index_with { { "rating" => "developing", "missed" => [ "m" ] } })
            get root_path
          end
          [ -> { exercise and get root_path },
            -> { submit!(exercise) and get root_path },
            -> { get history_path },
            reviewed ].each do |render|
            render.call
            ANSWER_KEY_MARKERS.each { |secret| expect(response.body).not_to include(secret) }
            REVIEWED_ONLY_MARKERS.each { |marker| expect(response.body).not_to include(marker) } unless render == reviewed
          end
        end
      end
    end
  end

  it "keeps the PR Review case and key off Today and History" do
    exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => {
        "review_variant" => "pr_review", "scenario" => "Public booking scenario", "question" => "Review the change.",
        "answer_key" => { "case" => "acceptable", "reason" => "PRIVATE-PR-REVIEW-REASON" }
      } })
    get root_path
    expect(response.body).to include("Public booking scenario")
    expect(response.body).not_to include("PRIVATE-PR-REVIEW-REASON", "answer_key")

    submit!(exercise)
    get history_path
    expect(response.body).to include("Review the change.")
    expect(response.body).not_to include("PRIVATE-PR-REVIEW-REASON", "answer_key")
  end

  describe "a multi-file code review" do
    let(:files) do
      { "file_1_path" => "app/models/cr_order.rb", "file_1_code" => "cr_order_a = 1\ncr_order_b = 2\ncr_order_c = 3",
        "file_1_changed_lines" => [ 2, 3 ],
        "file_2_path" => "app/models/cr_item.rb", "file_2_code" => "cr_item_a = 1", "file_2_changed_lines" => [] }
    end
    let(:exercise) do
      code_review = PAYLOADS.fetch("code_review").except("snippet").merge(files)
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                            problem_set: { "code_review" => code_review, "pattern" => PAYLOADS.fetch("pattern") })
    end

    def file_pieces = Nokogiri::HTML(response.body).css("details.comparison-piece[open]")

    it "shows each file open under its path, with its changed lines marked and named, in every render" do
      [ -> { exercise and get root_path }, -> { submit!(exercise) and get root_path }, -> { get history_path } ].each do |render|
        render.call

        expect(file_pieces.map { |piece| piece.at_css("summary").text.strip })
          .to eq([ "app/models/cr_order.rb — changed lines 2–3", "app/models/cr_item.rb" ])
        expect(file_pieces.first.css(".code-line-changed").map(&:text)).to eq([ "cr_order_b = 2", "cr_order_c = 3" ])
        expect(file_pieces.last.css(".code-line-changed")).to be_empty
        expect(file_pieces.map { |piece| piece.at_css("pre.snippet > code.highlight.numbered")["style"] })
          .to eq([ "--number-width: 1", "--number-width: 1" ])
        expect(page_text).to include("cr_item_a = 1")
        %w[CR-SECRET-ISSUE CR-SECRET-WHY CR-SECRET-FIX].each { |secret| expect(response.body).not_to include(secret) }
      end
    end
  end

  describe "a reviewed, tagged day that offers the short version" do
    let(:exercise) { exercise_for(:challenge, :plan_review) }

    before do
      ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails", tagline: "SV-TAGLINE",
                               explanation: "SV-EXPLANATION", code_example: "SV-CODE", senior_lens: "SV-LENS")
      DailyResponse.create!(
        user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        answers: exercise.active_section_keys.index_with { |key| answer_for(key) },
        concept_tags: exercise.active_section_keys.index_with { |key| PAYLOADS.dig(key, "concept") },
        ai_review: { "code_review" => { "rating" => "developing", "missed" => [ "REVIEW-MISSED" ], "essential_gaps" => [ 0 ] } }
      )
    end

    def page_outside_short_version
      get root_path
      page = Nokogiri::HTML(response.body)
      page.css("details.review-short-version, meta[name=csrf-token], meta[name=csp-nonce], input[name=authenticity_token]").each(&:remove)
      page.xpath("//@nonce").each(&:remove)
      page.to_html.gsub(/>\s+</, "><")
    end

    it "adds the block and changes nothing else on the page" do
      get root_path
      with_block = page_outside_short_version
      expect(Nokogiri::HTML(response.body).css("details.review-short-version").size).to eq(1)

      allow_any_instance_of(ReviewShortVersion).to receive(:offered?).and_return(false)
      without_block = page_outside_short_version

      expect(Nokogiri::HTML(response.body).css("details.review-short-version")).to be_empty
      expect(with_block).to eq(without_block)
    end
  end
end
