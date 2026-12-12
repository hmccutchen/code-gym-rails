require "rails_helper"

RSpec.describe "Finding practice on learner pages", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  before { login_as(user) }

  def stored_finding(date, status: "scheduled")
    day = finding_source_response(user, date: date)
    source = FindingSource.for(day, "code_review")
    day.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: status,
      scheduled_at: (Time.current if status == "scheduled"))
  end

  describe "the teaching link under a finding" do
    def resource_links(path)
      get path
      Nokogiri::HTML(response.body).css(".finding-choice .finding-resource a").map { |link| link["href"] }
    end

    let(:lesson_link) { learn_lesson_path(lesson: "reading_unfamiliar_code", anchor: "read-in-passes") }
    let(:concept_link) { learn_concept_path(bucket: "ruby_rails", concept: "n_plus_one") }

    def write_reference(concept = "n_plus_one")
      ConceptReference.create!(user: user, concept: concept, language: "ruby_rails", tagline: "One query per row.",
        explanation: "Loading each parent's association separately.", code_example: "orders.each { |o| o.customer }")
    end

    it "links the lesson on Today and History while the concept page is unwritten" do
      finding_source_response(user)
      [ root_path, history_path ].each do |path|
        expect(resource_links(path)).to eq([ lesson_link ])
      end
      expect(response.body).to include(I18n.t("finding_practices.resource.lead"))
    end

    it "links the lesson under a later section when an earlier section's short version shows the same concept" do
      day = finding_source_response(user)
      write_reference
      exercise = day.daily_exercise
      exercise.update!(section_order: %w[pattern code_review],
        problem_set: exercise.problem_set.merge("pattern" => { "concept" => "n_plus_one", "question" => "How would you load the report?" }))
      day.update!(answers: day.answers.merge("pattern" => "Load each customer inside the loop."),
        concept_tags: day.concept_tags.merge("pattern" => "n_plus_one"), section_ratings: day.section_ratings.merge("pattern" => "right_level"),
        ai_review: day.ai_review.merge("pattern" => { "rating" => "developing", "missed" => [ "The loop issues one query per customer." ] }))

      get history_path
      page = Nokogiri::HTML(response.body)
      expect(page.css(".review-short-version").length).to eq(1)
      expect(page.css(".finding-choice").length).to eq(1)
      expect(page.css(".finding-choice .finding-resource a").map { |link| link["href"] }).to eq([ lesson_link ])
    end

    it "links the lesson section instead when the review's short version already shows the concept" do
      finding_source_response(user)
      write_reference
      get history_path
      expect(Nokogiri::HTML(response.body).css(".review-short-version")).to be_present
      expect(resource_links(history_path)).to eq([ lesson_link ])
    end

    it "links the concept page on Progress only once the learner has written it" do
      stored_finding(Date.yesterday)
      expect(resource_links(progress_path)).to eq([ lesson_link ])
      write_reference
      expect(resource_links(progress_path)).to eq([ concept_link ])
    end

    it "shows no line when nothing qualifies" do
      finding_source_response(user)
      allow(FindingResource).to receive(:for).and_return(nil)
      get history_path
      expect(Nokogiri::HTML(response.body).css(".finding-resource")).to be_empty
      expect(response.body).not_to include(I18n.t("finding_practices.resource.lead"))
    end
  end

  describe "why Today includes a scheduled exercise" do
    let(:practice) { stored_finding(Date.yesterday) }
    let(:section) do
      { "concept" => "n_plus_one", "snippet" => "invoices.each { |i| notify(i.owner.name) }",
        "question" => "What would you change in this report?" }
    end
    let(:target) { FindingJudgment.target_for(practice.current_source, section, "notify(i.owner.name)") }
    let(:receipt) { { "finding_target" => target, "finding_acceptance" => practice.acceptance_identity } }
    let(:exercise) do
      user.daily_exercises.create!(plan_notes: receipt, date: Date.current, generated_at: Time.current, section_order: %w[code_review pattern],
        problem_set: { "code_review" => section, "pattern" => { "question" => "How would you organize the report?" } })
    end
    let(:reason) { "This exercise follows up on a finding you scheduled for practice." }

    it "explains only the delivered section without revealing the earlier reasoning" do
      exercise
      get root_path
      page = Nokogiri::HTML(response.body)
      expect(page.css("[data-section-fold]").select { |card| card.text.include?(reason) }.map { |card| card["data-section-fold"] }).to eq([ "code_review" ])
      expect(response.body).not_to include(practice.criterion, practice.finding_text, practice.answer_quote, practice.artifact_quote, practice.finding_key)
      expect(response.body).not_to include(history_path(review: practice.source_response_id))
      expect(response.body).not_to include(I18n.t("finding_practices.resource.lead"), learn_lesson_path(lesson: "reading_unfamiliar_code"), "#read-in-passes")

      practice.update!(status: "deferred")
      practice.accept_for_practice!
      get root_path
      expect(response.body).to include(reason)
    end

    it "keeps a different language's copy of the artifact from posing as the delivered exercise" do
      exercise.update!(language: "javascript")
      get root_path
      expect(response.body).not_to include(reason)
    end

    it "keeps the editable hint off a submitted exercise and History" do
      user.daily_responses.create!(date: Date.current, daily_exercise: exercise, submitted_at: Time.current)
      [ root_path, history_path ].each do |path|
        get path
        expect(response.body).not_to include(reason)
      end
    end

    it "omits the explanation when a target or its acceptance cannot be verified" do
      foreign = finding_source_response(create_fake_provider_user, date: Date.yesterday)
      other = FindingSource.for(foreign, "code_review")
      [
        {}, { "finding_maintenance" => practice.acceptance_identity }, receipt.except("finding_acceptance"),
        receipt.deep_merge("finding_acceptance" => { "scheduled_at" => 1.day.from_now.utc.iso8601(6) }),
        receipt.merge("finding_target" => "legacy"), receipt.deep_merge("finding_acceptance" => { "scheduled_at" => "incorrect" }),
        receipt.deep_merge("finding_target" => { "artifact_digest" => "changed-after-judging" }),
        receipt.merge("finding_target" => FindingJudgment.target_for(other, section, "notify(i.owner.name)"))
      ].each do |notes|
        exercise.update!(plan_notes: notes)
        get root_path
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(reason)
      end
    end
  end

  it "offers the same grounded choice on submitted Today and History without saving it" do
    day = finding_source_response(user)
    [ root_path, history_path ].each do |path|
      expect { get path }.not_to change(FindingPractice, :count)
      card = Nokogiri::HTML(response.body).at_css(".finding-choice")
      expect(card.text).to include(FindingSource.for(day, "code_review").finding_text, "Practice next session", "Not now")
      expect(card.text).to include("Practice now")
    end
  end

  it "omits a recommendation when the review cannot ground the finding" do
    day = finding_source_response(user)
    day.update_columns(ai_review: { "code_review" => { "rating" => "solid", "correct" => [ "Good work" ] } })
    get history_path
    expect(Nokogiri::HTML(response.body).css(".finding-choice")).to be_empty
  end

  it "shows explicit replacement choices at capacity without selecting one" do
    resting = (1..FindingPractice::SCHEDULE_LIMIT).map { |offset| stored_finding(offset.days.ago.to_date) }
    day = finding_source_response(user)
    get history_path
    card = Nokogiri::HTML(response.body).at_css("#response-#{day.id} .finding-choice")
    expect(card.css('input[name="replace_id"]').map { |input| input["value"].to_i }).to match_array(resting.map(&:id))
    expect(card.css("button").map(&:text)).not_to include("Practice next session")
  end

  it "shows the specific supported improvement and both linked attempts on Progress" do
    source = finding_source_response(user, date: Date.yesterday)
    later = finding_source_response(user)
    evidence = FindingReviewEvidence::Evidence.new(outcome: "addressed", assistance: "simplified", source_response_id: source.id,
      source_date: source.date, response_id: later.id, work_date: later.date, section_key: "code_review",
      finding_text: "You missed the query per order.", original_answer_quote: "It runs one query.", artifact_quote: "order.customer", answer_quote: "Each order loads its customer.",
      effect: "normal_retry")
    allow(FindingReviewEvidence).to receive(:recent_for).with(user).and_return([ evidence ])
    get progress_path
    result = Nokogiri::HTML(response.body).at_css(".finding-result")
    expect(result.text).to include(evidence.finding_text, evidence.original_answer_quote, evidence.answer_quote, evidence.artifact_quote,
      "1 day later", "simplified exercise", "normal difficulty")
    expect(result.css("a").map { |link| link["href"] }).to contain_exactly(history_path(review: source.id), history_path(review: later.id))
    expect(result.text).not_to include("completed the practice", "mastered", "independently")
  end

  def completed_target(days_ago)
    key = "code_review"
    row = stored_finding((days_ago + 20).days.ago.to_date)
    section = { "concept" => "n_plus_one", "snippet" => "invoices.each { |i| notify(i.owner.name) }",
      "question" => "How does query count scale?", "pitched_at" => "mid_level", "practice_adjustment" => "normal" }
    target = FindingJudgment.target_for(row.current_source, section, "notify(i.owner.name)")
    date = days_ago.days.ago.to_date
    daily = user.daily_exercises.create!(date: date, generated_at: Time.current, section_order: [ key ], problem_set: { key => section },
      plan_notes: { "finding_target" => target, "finding_acceptance" => row.acceptance_identity })
    answer = "Preload owners to avoid one database read for each invoice."
    work = user.daily_responses.create!(date: date, daily_exercise: daily, answers: { key => answer }, concept_tags: { key => "n_plus_one" },
      section_ratings: { key => "right_level" }, submitted_at: Time.current)
    grader = instance_double(AiService)
    allow(grader).to receive(:review_sections) do
      binding = FindingTargetGrade.for(user: user, exercise: daily, response: work, section: key, target: target)
      raw = target.slice(*FindingTargetGrade::IDENTITY).merge("outcome" => "addressed", "artifact_quote" => target.fetch("artifact_quote"),
        "answer_quote" => "Preload owners")
      grade = FindingTargetGrade.apply({ "rating" => "solid", "rubric" => ReviewedSectionResults::RUBRIC_VERSION, "target_result" => raw }, binding)
      { key => { ok: true, review: grade } }
    end
    expect(ResponseReview.new(work, user: user, reviewer: grader).call.status).to eq(:ready)
    expect(row.reload.status).to eq("resolved")
    work
  end

  describe "the help used on a finding result" do
    def result_text(path, work)
      get path
      page = Nokogiri::HTML(response.body)
      (page.at_css("#response-#{work.id} .finding-result") || page.at_css(".finding-result")).text
    end

    it "names the recorded help on Today, History and Progress" do
      work = completed_target(0)
      work.update!(section_aids: { "sections" => { "code_review" => { "hint" => true, "duck_turns" => 1, "duck_cleared" => 0 } },
                                   "recorded" => true })
      line = "Before submitting, you opened the hint and asked the thinking partner."

      [ root_path, history_path, progress_path ].each { |path| expect(result_text(path, work)).to include(line) }
    end

    it "says an unrecorded answer has no record, and says nothing when no help was recorded" do
      work = completed_target(1)
      expect(result_text(history_path, work)).to include("Coding Gym didn't record the help used for this answer.")

      work.update!(section_aids: { "sections" => {}, "recorded" => true })
      expect(result_text(progress_path, work)).not_to include("Before submitting", "didn't record the help used")
    end
  end

  it "compares the learner's two answers across dated scheduled exercises while the source is uncontested" do
    later = completed_target(1)
    earlier = user.daily_responses.find(later.daily_exercise.finding_target.fetch("source_response_id"))
    source = FindingSource.for(earlier, "code_review")
    get progress_path
    result = Nokogiri::HTML(response.body).at_css(".finding-result")
    expect(result.css("q").map(&:text)).to include(source.answer_quote, "Preload owners")
    expect(result.text).to include("20 days later", "normal difficulty", I18n.l(earlier.date, format: :long), I18n.l(later.date, format: :long))
    expect(result.text).not_to include("mastered", "independently")

    contest_missed_claim(earlier)
    get progress_path
    expect(Nokogiri::HTML(response.body).css(".finding-result")).to be_empty
    get history_path
    expect(Nokogiri::HTML(response.body).at_css("#response-#{later.id} .finding-result").text).to include("Preload owners")
  end

  def projection_reads
    queries = []
    collect = lambda do |*, payload|
      table = payload[:sql][/FROM "(finding_practices|daily_responses|daily_exercises|review_follow_ups|review_objections)"/, 1]
      queries << table if table && !payload[:cached]
    end
    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { yield }
    queries.tally
  end

  it "runs no follow-up section query for History or Progress, where nothing reads one" do
    stored_finding(Date.yesterday)
    reads = [ history_path, progress_path ].to_h do |path|
      sections = []
      collect = ->(*, payload) { sections << payload[:sql] if payload[:sql].match?(/SELECT DISTINCT .*FROM "review_follow_ups"/) }
      ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { get path }
      expect(response).to have_http_status(:ok)
      [ path, sections.size ]
    end
    expect(reads).to eq(history_path => 0, progress_path => 0)
  end

  it "loads the recent Progress results and their different sources in a fixed number of reads" do
    first = completed_target(1)
    baseline = projection_reads { expect(FindingReviewEvidence.recent_for(user).map(&:response_id)).to eq([ first.id ]) }
    more = [ completed_target(2), completed_target(3) ]
    many = projection_reads do
      expect(FindingReviewEvidence.recent_for(user).map(&:response_id)).to eq([ first, *more ].map(&:id))
    end
    expect(many).to eq(baseline)
    expect(many.fetch("finding_practices")).to eq(1)
  end

  it "loads evidence once for the visible History page with multiple target reviews" do
    completed_target(1)
    baseline = projection_reads { get history_path }
    expect(Nokogiri::HTML(response.body).css(".finding-result").length).to eq(1)
    completed_target(2)
    completed_target(3)
    many = projection_reads { get history_path }
    expect(Nokogiri::HTML(response.body).css(".finding-result").length).to eq(3)
    expect(many).to eq(baseline)
  end

  it "loads only the visible History page's owned target practices" do
    work = completed_target(12)
    DailyResponse::HISTORY_PAGE_SIZE.times { |offset| finding_source_response(user, date: offset.days.ago.to_date) }
    target_reads = []
    collect = lambda do |*, payload|
      sql = payload[:sql]
      target_reads << sql if sql.include?('FROM "finding_practices"') && sql.match?(/"finding_practices"\."id" (?:=|IN)/)
    end
    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { get history_path }
    expect(target_reads).to be_empty
    expect(Nokogiri::HTML(response.body).css(".finding-result")).to be_empty

    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { get history_path, params: { page: 2 } }
    expect(target_reads.length).to eq(1)
    expect(Nokogiri::HTML(response.body).at_css("#response-#{work.id} .finding-result")).to be_present
    foreign = create_fake_provider_user(email: "other-batch@example.test")
    expect(FindingReviewEvidence.practices_for(foreign, [ work ])).to be_empty
  end

  it "opens the original submitted review on its current History page" do
    row = stored_finding(12.days.ago.to_date)
    DailyResponse::HISTORY_PAGE_SIZE.times { |i| finding_source_response(user, date: i.days.ago.to_date) }
    get history_path, params: { review: row.source_response_id }
    expect(response).to redirect_to(history_path(page: 2, anchor: "review-#{row.source_response_id}"))
    follow_redirect!
    expect(Nokogiri::HTML(response.body).at_css("details.review #review-#{row.source_response_id}")).to be_present
    other = finding_source_response(create_fake_provider_user)
    get history_path, params: { review: other.id }
    expect(response).to have_http_status(:not_found)
  end

  it "keeps a contested priority visible and removable without offering to restore or practice it" do
    stored = stored_finding(Date.yesterday)
    contest_missed_claim(stored.source_response)
    get progress_path
    doc = Nokogiri::HTML(response.body)
    expect(doc.at_css(".finding-progress").text).to include("Defer practice", "Cancel practice")
    expect(stored.reload.status).to eq("scheduled")

    stored.update!(status: "deferred")
    get progress_path
    saved = Nokogiri::HTML(response.body).at_css("details.finding-saved")
    expect(saved.css("a").map { |link| link["href"] }).to include(history_path(review: stored.source_response_id))
    expect(saved.text).not_to include("Restore to schedule")
  end

  it "restores a deferred finding through Progress and leaves it quiet in History" do
    stored_finding(Date.yesterday, status: "deferred")
    get progress_path
    expect(Nokogiri::HTML(response.body).at_css(".finding-choice").text).to include("Deferred", "Restore to schedule")
    get history_path
    saved = Nokogiri::HTML(response.body).at_css("details.finding-saved")
    expect(saved["open"]).to be_nil
    expect(saved.at_css(".finding-choice").text).to include("Restore to schedule")
  end
end
