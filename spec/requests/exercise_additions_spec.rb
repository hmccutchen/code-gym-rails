require "rails_helper"

RSpec.describe "Additional exercise requests", type: :request do
  let(:user) { create_fake_provider_user }
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "pattern" => FakeService::EXERCISE_PROBLEM_SET.fetch("pattern") }, section_order: %w[pattern])
  end

  before { login_as(user) }

  def body = response.parsed_body

  def status(scope: exercise.draft_scope, revision: 1)
    get exercise_additions_path, params: { draft_scope: scope, revision: revision }, headers: json
  end

  it "returns only newly appended cards without keys or old answer HTML" do
    content = FakeService::EXERCISE_PROBLEM_SET.fetch("code_review").deep_dup
    content["answer_key"] = { "issue" => "PRIVATE-ADDITION-KEY", "why_it_matters" => "secret", "fix" => "secret" }
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => content), section_order: %w[pattern code_review])

    status

    expect(response).to have_http_status(:ok)
    expect(body).to include("draft_scope" => exercise.draft_scope, "manifest_revision" => 2,
      "section_keys" => %w[pattern code_review], "submitted" => false)
    expect(body.fetch("cards").keys).to eq(%w[code_review])
    expect(body.fetch("cards").fetch("code_review")).to include('data-section-fold="code_review"')
    expect(response.body).not_to include("PRIVATE-ADDITION-KEY")
  end

  it "lists Authentic PR Review as a choice while preserving the canonical kind in status and accepted requests" do
    user.update!(skill_level: "mid_level")
    status
    expect(body.fetch("available_choices")).to include("code_review", "pr_review")
    expect(body.fetch("available_kinds")).to include("code_review")
    expect(body.fetch("available_kinds")).not_to include("pr_review")

    uuid = SecureRandom.uuid
    post exercise_additions_path, params: { request_uuid: uuid, kind: "pr_review",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:accepted)
    expect(body.fetch("operation")).to include("request_uuid" => uuid, "kind" => "code_review", "requested_variant" => "pr_review")
    status
    expect(body.fetch("operation")).to include("kind" => "code_review", "requested_variant" => "pr_review")
  end

  it "lists Authentic PR Review in the picker and status at every Code Review level" do
    KindDifficulty::LEVELS.each do |rung|
      user.update!(skill_level: rung)
      get root_path
      picker = Nokogiri::HTML5(response.body)
      expect(picker.at_css('input[name="addition_kind"][value="pr_review"]')).to be_present
      status
      expect(body.fetch("available_choices")).to include("code_review", "pr_review")
    end
  end

  it "groups the picker's choices under a visible legend for each family, in menu order" do
    get root_path
    picker = Nokogiri::HTML5(response.body)
    families = picker.css('fieldset.addition-family[data-exercise-addition-target="family"]')

    expect(families.map { |family| family.at_css("> legend").text })
      .to eq(ExerciseSection::Families::ALL.map { |family| I18n.t("section_families.#{family}") })
    expect(families.map { |family| family.matches?("[hidden]") }).to all(be(false))
    debugging = families.find { |family| family.at_css("> legend").text == I18n.t("section_families.debugging") }
    expect(debugging.css("label[data-kind]").map { |label| label["data-kind"] })
      .to eq(%w[debugging debugging_guided debugging_independent bug_hunt])
  end

  it "hides a family whose choices are all unavailable" do
    allow(ExerciseAddition).to receive(:available_choices).and_return(%w[code_review])
    get root_path
    picker = Nokogiri::HTML5(response.body)
    families = picker.css("fieldset.addition-family")
    shown = families.reject { |family| family.matches?("[hidden]") }

    expect(shown.map { |family| family.at_css("> legend").text }).to eq([ I18n.t("section_families.code_review") ])
    expect(families.size).to eq(ExerciseSection::Families::ALL.size)
  end

  it "offers Bug Hunt by name in the picker and status, and keeps the choice on accept and replay" do
    get root_path
    picker = Nokogiri::HTML5(response.body)
    expect(picker.at_css('label[data-kind="bug_hunt"]:not([hidden]) input[name="addition_kind"][value="bug_hunt"]')).to be_present

    status
    expect(body.fetch("available_choices")).to include("code_review", "bug_hunt")
    expect(body.fetch("available_kinds")).not_to include("bug_hunt")
    uuid = SecureRandom.uuid
    expect do
      post exercise_additions_path, params: { request_uuid: uuid, kind: "bug_hunt",
        draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    end.to have_enqueued_job(GenerateAdditionalExerciseJob).once
    expect(response).to have_http_status(:accepted)
    expect(body.fetch("operation")).to include("request_uuid" => uuid, "kind" => "code_review", "requested_variant" => "bug_hunt")

    post exercise_additions_path, params: { request_uuid: uuid, kind: "code_review",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(body.fetch("operation")).to include("request_uuid" => uuid, "kind" => "code_review", "requested_variant" => "bug_hunt")
    expect(exercise.exercise_additions.sole).to have_attributes(kind: "code_review", requested_variant: "bug_hunt")
  end

  it "offers each Code Review type in the picker and status, and stores the chosen type on its Code Review request" do
    user.update!(skill_level: "junior")
    get root_path
    picker = Nokogiri::HTML5(response.body)
    %w[application_code test_file schema_review].each do |type|
      expect(picker.at_css(%(label[data-kind="#{type}"]:not([hidden]) input[value="#{type}"]))).to be_present
    end
    expect(picker.at_css('label[data-kind="multi_file"][hidden]')).to be_present
    status
    expect(body.fetch("available_choices")).to include("application_code", "test_file", "schema_review")
    expect(body.fetch("available_choices")).not_to include("multi_file")

    user.update!(skill_level: "senior")
    status
    expect(body.fetch("available_choices")).to include("multi_file")
    uuid = SecureRandom.uuid
    post exercise_additions_path, params: { request_uuid: uuid, kind: "multi_file",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:accepted)
    expect(exercise.exercise_additions.sole).to have_attributes(kind: "code_review", requested_variant: "multi_file")
  end

  it "offers Debugging Guided and Independent in the picker and status, and stores the chosen mode on its Debugging request" do
    get root_path
    picker = Nokogiri::HTML5(response.body)
    %w[debugging_guided debugging_independent].each do |variant|
      expect(picker.at_css(%(label[data-kind="#{variant}"]:not([hidden]) input[value="#{variant}"]))).to be_present
    end
    status
    expect(body.fetch("available_choices")).to include("debugging_guided", "debugging_independent")

    post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "debugging_guided",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:accepted)
    expect(body.fetch("operation")).to include("kind" => "debugging", "requested_variant" => "debugging_guided")
    expect(exercise.exercise_additions.sole).to have_attributes(kind: "debugging", requested_variant: "debugging_guided")
  end

  it "offers Architecture Guided and Independent in the picker and status, and stores the chosen mode on its Architecture request" do
    get root_path
    picker = Nokogiri::HTML5(response.body)
    %w[architecture_guided architecture_independent].each do |variant|
      expect(picker.at_css(%(label[data-kind="#{variant}"]:not([hidden]) input[value="#{variant}"]))).to be_present
    end
    status
    expect(body.fetch("available_choices")).to include("architecture_guided", "architecture_independent")
    expect(body.fetch("available_choices")).not_to include("pattern_guided", "pattern_independent")

    post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "architecture_guided",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:accepted)
    expect(exercise.exercise_additions.sole).to have_attributes(kind: "architecture", requested_variant: "architecture_guided")
  end

  it "uses the kind's declared addition variant for the rendered picker, availability and request acceptance" do
    user.update!(skill_level: "mid_level")
    allow(ExerciseSection::CodeReview).to receive(:addition_variants).and_return([])
    get root_path
    page = Nokogiri::HTML5(response.body)
    expect(page.at_css('input[name="addition_kind"][value="code_review"]')).to be_present
    expect(page.at_css('input[name="addition_kind"][value="pr_review"]')).to be_nil
    status
    expect(body.fetch("available_choices")).not_to include("pr_review")
    post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "pr_review",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(exercise.exercise_additions).to be_empty
  end

  it "offers ordinary Code Review alone when the set language cannot host Authentic PR Review" do
    user.update!(skill_level: "mid_level")
    exercise.update!(language: "javascript")
    status
    expect(body.fetch("available_choices")).to include("code_review")
    expect(body.fetch("available_choices")).not_to include("pr_review")
  end

  it "returns the response authority's answered sections with appended cards" do
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review")),
      section_order: %w[pattern code_review])
    saved = exercise.create_daily_response!(user: user, date: exercise.date,
      answers: { "pattern" => "", "code_review" => "Move the query outside the loop." },
      section_ratings: { "code_review" => "right_level" })

    status

    expect(body.fetch("answered_sections")).to eq(saved.answered_sections)
    expect(body.fetch("submit_blocker")).to eq(saved.submit_blocker)
    expect(body.fetch("answered_sections")).to eq(%w[code_review])
  end

  it "does not render obsolete cards for another scope" do
    status(scope: "#{exercise.id}-1", revision: 0)

    expect(response).to have_http_status(:conflict)
    expect(body).not_to have_key("cards")
  end

  it "does not render another account's set" do
    other = create_fake_provider_user
    other_set = other.daily_exercises.create!(date: Date.current, generated_at: Time.current, problem_set: { "pattern" => {} })

    status(scope: other_set.draft_scope, revision: 0)

    expect(response).to have_http_status(:conflict)
    expect(body).not_to have_key("cards")
  end

  it "reports an expired operation without changing its status or enqueueing a job" do
    addition = exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "code_review",
      date: Date.current, draft_scope: exercise.draft_scope, status: "queued", created_at: 2.days.ago)

    expect { status }.not_to have_enqueued_job

    expect(body.fetch("operation")).to include("request_uuid" => addition.request_uuid, "status" => "queued", "expired" => true)
    expect(addition.reload.status).to eq("queued")
  end

  it "accepts an explicitly requested excluded kind without changing the learner's preferences" do
    user.update!(excluded_section_kinds: %w[challenge])
    original = user.attributes.slice("daily_section_kinds", "section_kind_weights", "excluded_section_kinds")
    uuid = SecureRandom.uuid

    post exercise_additions_path, params: { request_uuid: uuid, kind: "challenge",
      draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json

    expect(response).to have_http_status(:accepted)
    expect(body.fetch("operation")).to include("request_uuid" => uuid, "kind" => "challenge", "status" => "queued")
    expect(user.reload.attributes.slice(*original.keys)).to eq(original)
  end

  it "rejects a malformed revision instead of returning existing cards" do
    status(revision: "not-a-revision")

    expect(response).to have_http_status(:unprocessable_content)
    expect(body).not_to have_key("cards")
  end

  it "moves only the shown paused set on Add while polling leaves its date alone" do
    allow(HeldSetLookup).to receive(:enabled?).and_return(true)
    user.update!(paused_generation_at: 3.days.ago)
    exercise.update!(date: Date.yesterday)
    original_scope = exercise.draft_scope

    status(scope: original_scope)
    expect(exercise.reload.date).to eq(Date.yesterday)

    post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "code_review",
      draft_scope: "#{exercise.id}-1", revision: 1 }.to_json, headers: json
    expect(response).to have_http_status(:conflict)
    expect(exercise.reload.date).to eq(Date.yesterday)

    post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "code_review",
      draft_scope: original_scope, revision: 1 }.to_json, headers: json

    expect(response).to have_http_status(:accepted)
    expect(exercise.reload.date).to eq(Date.current)
    expect(exercise.exercise_additions.sole.date).to eq(Date.current)
  end

  describe "an unpaused set left open past midnight, with HELD_SET_LOOKUP off" do
    let(:yesterday) { Date.new(2026, 11, 17) }

    around { |example| travel_to(Time.utc(2026, 11, 18, 2)) { example.run } }

    before do
      stub_env("HELD_SET_LOOKUP" => nil)
      exercise.update!(date: yesterday)
      exercise.create_daily_response!(user: user, date: yesterday, answers: { "pattern" => "draft" })
    end

    def add(scope = exercise.draft_scope)
      post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "code_review",
        draft_scope: scope, revision: 1 }.to_json, headers: json
    end

    it "accepts and completes the Add without moving the set or its draft off their date" do
      add
      expect(response).to have_http_status(:accepted)

      GenerateAdditionalExerciseJob.perform_now(addition_id: exercise.exercise_additions.sole.id)

      expect(exercise.exercise_additions.sole.status).to eq("succeeded")
      expect(exercise.reload.active_section_keys).to eq(%w[pattern code_review])
      expect(exercise.date).to eq(yesterday)
      expect(exercise.daily_response.reload.date).to eq(yesterday)
    end

    it "dates the addition with the set's own day" do
      add

      expect(exercise.exercise_additions.sole.date).to eq(yesterday)
    end

    it "refuses the old set once a newer set dated today exists" do
      user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
        problem_set: { "pattern" => FakeService::EXERCISE_PROBLEM_SET.fetch("pattern") }, section_order: %w[pattern])

      add

      expect(response).to have_http_status(:not_found)
      expect(exercise.exercise_additions).to be_empty
      expect(exercise.reload.date).to eq(yesterday)
    end
  end

  it "rejects a malformed request identity without enqueueing paid work" do
    expect do
      post exercise_additions_path, params: { request_uuid: "invalid", kind: "code_review",
        draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    end.not_to have_enqueued_job

    expect(response).to have_http_status(:unprocessable_content)
    expect(body.fetch("status")).to eq("invalid")
    expect(exercise.exercise_additions).to be_empty
  end

  describe "mapping acceptance outcomes" do
    def request_addition
      post exercise_additions_path, params: { request_uuid: SecureRandom.uuid, kind: "code_review",
        draft_scope: exercise.draft_scope, revision: 1 }.to_json, headers: json
    end

    { accepted: 202, replayed: 200, not_current: 404, deleted: 404, stale: 409,
      invalid: 422, manifest_changed: 409, submitted: 409, busy: 409,
      key_required: 422, unavailable: 409, failed: 503 }.each do |outcome, code|
      it "maps #{outcome} to HTTP #{code}" do
        allow(ExerciseAdditionRequest).to receive(:call).and_return(
          ExerciseAdditionRequest::Outcome.new(status: outcome, addition: nil))

        request_addition

        expect(response.status).to eq(code)
        if %i[accepted replayed].include?(outcome)
          expect(body.fetch("draft_scope")).to eq(exercise.draft_scope)
        else
          expect(body.fetch("error")).to be_present
        end
        expect(body).not_to have_key("cards") if %i[not_current deleted stale].include?(outcome)
      end
    end

    it "raises for an unknown outcome instead of hiding a missing mapping" do
      allow(ExerciseAdditionRequest).to receive(:call).and_return(
        ExerciseAdditionRequest::Outcome.new(status: :unknown, addition: nil))

      expect { request_addition }.to raise_error(ArgumentError, /Unhandled addition outcome/)
    end
  end

  it "refuses a future manifest revision without returning cards" do
    status(revision: 4)

    expect(response).to have_http_status(:conflict)
    expect(body).not_to have_key("cards")
  end
end
