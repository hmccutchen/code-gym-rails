require "rails_helper"

RSpec.describe "Immediate finding practice pages", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:original) { finding_source_response(user) }
  let(:source) { FindingSource.for(original, "code_review") }
  let(:practice) { original.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available") }
  let(:artifact) do
    { "title" => "Shipment notices", "snippet" => "shipments.each { |s| notify(s.owner) }",
      "question" => "How many queries are made?", "answer_key" => { "issue" => "Private solution" },
      "teaching_note" => "Private teaching note" }
  end
  let(:target) { { "finding_key" => "private binding" } }

  before { login_as(user) }

  it "shows only public task fields and links to the same ready attempt from Today and History" do
    attempt = practice.create_finding_practice_attempt!(status: "ready", language: "ruby_rails", artifact: artifact, target: target)
    [ root_path, history_path ].each do |path|
      get path
      expect(Nokogiri::HTML(response.body).at_xpath(%q{//a[normalize-space()="Resume practice"]})["href"]).to eq(finding_practice_attempt_path(attempt))
    end
    get finding_practice_attempt_path(attempt)
    expect(response.body).to include("Shipment notices", "How many queries are made?", "Submit practice answer")
    expect(response.body).not_to include("Private solution", "Private teaching note", "private binding")
    expect(Nokogiri::HTML(response.body).text).not_to include(source.finding_text)
  end

  it "links one teaching resource only while the attempt waits for an answer" do
    attempt = practice.create_finding_practice_attempt!(status: "ready", language: "ruby_rails", artifact: artifact, target: target)
    links = lambda do
      get finding_practice_attempt_path(attempt)
      Nokogiri::HTML(response.body).css(".finding-resource a").map { |link| link["href"] }
    end
    expect(links.call).to eq([ learn_lesson_path(lesson: "reading_unfamiliar_code", anchor: "read-in-passes") ])
    ConceptReference.create!(user: user, concept: "n_plus_one", language: "ruby_rails", tagline: "One query per row.")
    expect(links.call).to eq([ learn_concept_path(bucket: "ruby_rails", concept: "n_plus_one") ])

    attempt.update_columns(status: "grading_failed", answer: "One extra query per shipment.")
    expect(links.call).to eq([])
    attempt.update_columns(status: "completed", result: { "outcome" => "addressed", "feedback" => "You identified the repeated reads." })
    expect(links.call).to eq([])
    expect(response.body).not_to include(I18n.t("finding_practices.resource.lead"))
  end

  context "with a System Design finding" do
    let(:original) { finding_source_response(user, kind: "system_design") }
    let(:source) { FindingSource.for(original, "system_design") }
    let(:artifact) do
      { "scenario" => "Freezers report temperatures each minute.", "question" => "Design how each reading becomes a page.",
        "functional_requirements" => [ "Page once per incident." ], "constraints" => [ "The gateway resends unacknowledged readings." ],
        "answer_key" => { "reference_design" => "Private solution" } }
    end

    it "lists the task's requirements and constraints and never the reference design" do
      attempt = practice.create_finding_practice_attempt!(status: "ready", language: "ruby_rails", artifact: artifact, target: target)
      get finding_practice_attempt_path(attempt)
      doc = Nokogiri::HTML(response.body)
      expect(doc.css(".design-list li").map(&:text)).to eq([ "Page once per incident.", "The gateway resends unacknowledged readings." ])
      expect(doc.css(".design-list-heading").map(&:text)).to eq(%w[Requirements Constraints])
      expect(response.body).not_to include("Private solution")
    end
  end

  it "offers to resume an already delivered attempt after its source claim is contested" do
    attempt = practice.create_finding_practice_attempt!(status: "ready", language: "ruby_rails", artifact: artifact, target: target)
    contest_missed_claim(original)
    get history_path
    doc = Nokogiri::HTML(response.body)
    expect(doc.css("a").select { |link| link["href"] == finding_practice_attempt_path(attempt) }.map(&:text)).to include("Resume practice")
    expect(doc.css(".finding-choice")).to be_empty
  end

  it "removes generation retry controls for a contested source while keeping its original review accessible" do
    attempt = practice.create_finding_practice_attempt!(status: "generation_failed", language: "ruby_rails")
    contest_missed_claim(original)
    get finding_practice_attempt_path(attempt)
    doc = Nokogiri::HTML(response.body)
    expect(doc.text).to include("You contested the original review claim.")
    expect(doc.css("form").map { |form| form["action"] }).not_to include(retry_finding_practice_attempt_path(attempt))
    expect(doc.css("a").map { |link| link["href"] }).to include(history_path(review: original.id))
  end

  it "keeps later scheduling available when the original language is no longer eligible" do
    original
    user.update!(language: "javascript")
    get history_path
    card = Nokogiri::HTML(response.body).at_css(".finding-choice")
    expect(card.text).to include("Practice next session", "Not now")
    expect(card.text).not_to include("Practice now")
  end

  it "reads paused concepts once for all eligible reviews on the visible History page" do
    3.times { |offset| finding_source_response(user, date: offset.days.ago.to_date) }
    reads = []
    collect = lambda do |*, payload|
      sql = payload.fetch(:sql)
      reads << sql if sql.include?('FROM "concept_masteries"') && sql.include?('"tier"')
    end
    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { get history_path }
    expect(Nokogiri::HTML(response.body).css("button").count { |button| button.text == "Practice now" }).to eq(3)
    expect(reads.size).to eq(1)
  end

  it "loads attempts together across reviewed sections on Today, including a finding without an attempt" do
    challenge = finding_source_response(user, date: Date.yesterday, kind: "challenge")
    exercise = original.daily_exercise
    exercise.update!(section_order: %w[code_review challenge], problem_set: exercise.problem_set.merge(challenge.daily_exercise.problem_set))
    original.update!(%w[answers concept_tags section_ratings ai_review].index_with { |field| original[field].merge(challenge[field]) })
    evidence = FindingSource.for(original, "challenge")
    original.finding_practices.create!(**evidence.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available")
    attempt = practice.create_finding_practice_attempt!(status: "ready", language: "ruby_rails", artifact: artifact, target: target)

    reads = []
    collect = ->(*, payload) { reads << payload[:sql] if payload[:sql].include?('FROM "finding_practice_attempts"') }
    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { get root_path }

    review = Nokogiri::HTML(response.body)
    expect(review.at_xpath(%q{//a[normalize-space()="Resume practice"]})["href"]).to eq(finding_practice_attempt_path(attempt))
    expect(review.css("button").map(&:text)).to include("Practice now")
    expect(reads.size).to eq(1)
  end

  it "offers retry for a failed review while keeping the submitted answer frozen" do
    attempt = practice.create_finding_practice_attempt!(status: "grading_failed", language: "ruby_rails",
      artifact: artifact, target: target, answer: "One extra query per shipment.")
    get finding_practice_attempt_path(attempt)
    doc = Nokogiri::HTML(response.body)
    expect(doc.text).to include(attempt.answer, "Your answer is saved")
    expect(doc.css("textarea")).to be_empty
    expect(doc.css("form").map { |form| form["action"] }).to include(retry_finding_practice_attempt_path(attempt))
  end

  it "shows a cued result, keeps future scheduling optional, and leaves dismissal quiet" do
    attempt = practice.create_finding_practice_attempt!(status: "completed", language: "ruby_rails", artifact: artifact, target: target,
      answer: "One extra query per shipment.", result: { "outcome" => "addressed", "feedback" => "You identified the repeated reads.",
        "artifact_quote" => "notify(s.owner)", "answer_quote" => "per shipment" })
    get finding_practice_attempt_path(attempt)
    expect(response.body).to include("in this cued attempt", "You identified the repeated reads.", "Practice next session")
    expect(Nokogiri::HTML(response.body).text).to include(source.finding_text)
    expect(practice.reload.status).to eq("available")

    practice.update!(status: "dismissed")
    get finding_practice_attempt_path(attempt)
    expect(response.body).not_to include("Practice next session", "Restore to schedule")
    get history_path
    card = Nokogiri::HTML(response.body).at_css("details.finding-saved")
    expect(card["open"]).to be_nil
    expect(card.text).to include("View practice result")

    practice.update!(status: "resolved")
    get history_path
    expect(response.body).to include("View practice result")
    expect(response.body).not_to include("Practice now", "Restore to schedule")
  end

  it "keeps a completed result accessible from the original review after a formal objection" do
    attempt = practice.create_finding_practice_attempt!(status: "completed", language: "ruby_rails", artifact: artifact, target: target,
      answer: "One extra query per shipment.", result: { "outcome" => "addressed", "feedback" => "You identified the repeated reads.",
        "artifact_quote" => "notify(s.owner)", "answer_quote" => "per shipment" })
    contest_missed_claim(original)
    expect(practice.reload.current_source).to be_nil

    [ history_path, root_path ].each do |path|
      get path
      review = Nokogiri::HTML(response.body)
      expect(review.css("form").map { |form| form["action"] }).not_to include(response_finding_practice_attempt_path(original),
        response_finding_practice_path(original))
      link = review.at_xpath(%q{//a[normalize-space()="View practice result"]})
      expect(link&.[]("href")).to eq(finding_practice_attempt_path(attempt))
      get link["href"]
      expect(response.body).to include(attempt.answer, attempt.result.fetch("feedback"))
      expect(response.body).not_to include("Practice next session", "Submit practice answer")
    end
  end

  it "raises when the practice action returns an unrecognized outcome" do
    outcome = ImmediateFindingPractice::Outcome.new(:unexpected, nil, nil)
    allow(ImmediateFindingPractice).to receive(:start).and_return(outcome)

    expect {
      post response_finding_practice_attempt_path(original), params: { section_key: source.section_key, finding_key: source.finding_key }
    }.to raise_error(ArgumentError, /unknown.*unexpected/i)
  end

  it "returns 404 for another learner's attempt on every member action" do
    other = create_fake_provider_user(email: "other-attempt@example.test")
    day = finding_source_response(other)
    evidence = FindingSource.for(day, "code_review")
    row = day.finding_practices.create!(**evidence.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available")
    attempt = row.create_finding_practice_attempt!(status: "generation_failed", language: "ruby_rails")
    get finding_practice_attempt_path(attempt)
    expect(response).to have_http_status(:not_found)
    patch finding_practice_attempt_path(attempt), params: { answer: "A different user's attempt." }
    expect(response).to have_http_status(:not_found)
    post retry_finding_practice_attempt_path(attempt)
    expect(response).to have_http_status(:not_found)
  end
end
