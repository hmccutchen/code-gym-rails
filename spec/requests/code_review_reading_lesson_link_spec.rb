require "rails_helper"

RSpec.describe "The reading lesson link on a Guided Code Review section", type: :request do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:lesson_path) { learn_lesson_path(lesson: "reading_unfamiliar_code") }
  let(:link_text) { I18n.t("responses.learn_lesson.link", name: "reading_unfamiliar_code".humanize) }

  before { login_as(user) }

  def ingested(raw, mode: "guided", **options)
    ProblemSetIngest.call({ "code_review" => raw.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
      daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "junior" }, support_modes: { "code_review" => mode }, **options)
      .problem_set.fetch("code_review")
  end

  def formats
    {
      "single-file" => ingested(FakeService::CodeReview::GUIDED),
      "multi-file" => ingested(FakeService::GUIDED_MULTI_FILE_CODE_REVIEW, code_review_files: 2..2),
      "acceptable PR" => pr_section("acceptable"),
      "flawed PR" => pr_section("flawed")
    }
  end

  def pr_section(target)
    ingested(FakeService::PrReview.section(target, guided: true), code_review_mode: :pr_review, code_review_files: 2..2,
      pr_review_target: target)
  end

  def todays_set(section, submitted: false)
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => section }, section_order: [ "code_review" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
    user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: {}, section_ratings: {},
      submitted_at: (Time.current if submitted))
  end

  def lesson_links
    Nokogiri::HTML(response.body).css("a[href^='#{lesson_path}']")
  end

  it "offers the lesson once, as a plain optional link inside the card, on each Guided format before submission" do
    formats.each do |name, section|
      DailyExercise.where(user: user).destroy_all
      todays_set(section)
      get root_path

      expect(lesson_links.size).to eq(1), name
      link = lesson_links.first
      expect([ link["href"], link.text, link["data-action"] ]).to eq([ lesson_path, link_text, nil ]), name
      expect(link.ancestors("details.section[data-section-fold='code_review']")).not_to be_empty, name
    end
  end

  it "words the link the same on an acceptable PR and a flawed PR" do
    rendered = %w[acceptable flawed].map do |target|
      DailyExercise.where(user: user).destroy_all
      todays_set(pr_section(target))
      get root_path
      lesson_links.first&.parent&.to_html
    end

    expect(rendered.first).to be_present
    expect(rendered.uniq.size).to eq(1)
  end

  it "leaves the link off an Independent Code Review section" do
    todays_set(ingested(FakeService::CodeReview::INDEPENDENT, mode: "independent"))
    get root_path

    expect(response.body).to include(CGI.escapeHTML(FakeService::CodeReview::INDEPENDENT["question"]))
    expect(lesson_links).to be_empty
  end

  it "leaves the link off a submitted Guided section" do
    todays_set(ingested(FakeService::CodeReview::GUIDED), submitted: true)
    get root_path

    expect(lesson_links).to be_empty
  end

  it "leaves the link off a section practising a scheduled finding" do
    day = finding_source_response(user, date: Date.yesterday)
    practice = day.finding_practices.create!(**FindingSource.for(day, "code_review").to_h.slice(*FindingPractice::SOURCE_FIELDS),
      status: "scheduled", scheduled_at: Time.current)
    section = { "concept" => "n_plus_one", "snippet" => "invoices.each { |i| notify(i.owner.name) }",
                "question" => "What would you change in this report?", "support_mode" => "guided" }
    target = FindingJudgment.target_for(practice.current_source, section, "notify(i.owner.name)")
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, section_order: [ "code_review" ],
      plan_notes: { "finding_target" => target, "finding_acceptance" => practice.acceptance_identity },
      problem_set: { "code_review" => section })
    get root_path

    expect(response.body).to include(I18n.t("finding_practices.scheduled_reason"))
    expect(lesson_links).to be_empty
  end

  it "records no help used when the learner opens it" do
    saved = todays_set(formats.fetch("single-file"))
    get root_path
    before = saved.reload.attributes

    get lesson_links.first["href"]

    expect(response).to have_http_status(:ok)
    expect(saved.reload.attributes).to eq(before)
    expect(saved.section_aids).to eq({})
  end
end
