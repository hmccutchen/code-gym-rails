require "rails_helper"

RSpec.describe "Debugging stages", type: :request do
  let(:user) { create_fake_provider_user }
  let(:case_data) { FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level") }

  let!(:exercise) do
    DailyExercise.create!(
      user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[code_review debugging],
      problem_set: { "code_review" => FakeService::EXERCISE_PROBLEM_SET["code_review"], "debugging" => case_data }
    )
  end

  before { login_as(user) }

  def reveal(stage:, answer: "It could be a retry or a double click. I'd check the job log first.", scope: exercise.draft_scope)
    post debugging_stage_responses_path,
         params: { section: "debugging", stage: stage, draft_scope: scope, answers: { debugging: answer } }, as: :json
  end

  def autosave(answer, stage: nil, submit: nil)
    params = { response: { answers: { "debugging" => answer }, draft_scope: exercise.draft_scope,
                           manifest_revision: exercise.manifest_revision } }
    params[:response][:stages] = { "debugging" => stage } if stage
    params[:response].merge!(submit: submit, section_ratings: { "debugging" => "right_level" }) if submit
    post responses_path, params: params, as: :json
  end

  def stored = user.daily_responses.find_by(date: Date.current)
  def body = JSON.parse(response.body)

  it "freezes the open stage, clears the draft and returns the next stage rendered by the server" do
    autosave("draft text")
    reveal(stage: 1)

    expect(response).to have_http_status(:ok)
    expect(body).to include("status" => "ok", "stage" => 2, "final" => false, "draft" => "")
    expect(body["stage_html"]).to include("Stage 2 of 3", "one enqueue at 10:02:11")
    expect(body["stage_html"]).not_to include("idempotency key")
    expect(stored.frozen_debugging_stages("debugging").map { |stage| stage["answer"] })
      .to eq([ "It could be a retry or a double click. I'd check the job log first." ])
    expect(stored.answers["debugging"]).to eq("")
  end

  it "marks the last stage final" do
    reveal(stage: 1)
    reveal(stage: 2, answer: "The retry charged again.")

    expect(body).to include("stage" => 3, "final" => true)
    expect(body["stage_html"]).to include("no idempotency key")
  end

  it "renders the frozen stage with the answer as stored, so the page shows what was locked in" do
    reveal(stage: 1, answer: "It could be a retry.")

    expect(body["frozen_html"]).to include("Stage 1 of 3", stored.frozen_debugging_stages("debugging").sole["answer"])
    expect(body.keys).to match_array(%w[status stage final frozen_html stage_html draft])
  end

  it "answers a repeat of the stage just frozen with the same reveal, the stored answer and the stored next-stage draft, and changes nothing" do
    reveal(stage: 1)
    first = body
    autosave("Another tab's stage 2 draft", stage: "2")
    reveal(stage: 1, answer: "something else")

    expect(response).to have_http_status(:ok)
    expect(body).to eq(first.merge("draft" => "Another tab's stage 2 draft"))
    expect(body["frozen_html"]).to include(CGI.escapeHTML("I'd check the job log first."))
    expect(body["frozen_html"]).not_to include("something else")
    expect(stored.frozen_debugging_stage_count("debugging")).to eq(1)
    expect(stored.answers["debugging"]).to eq("Another tab's stage 2 draft")
  end

  it "keeps another tab's next-stage draft when a repeating tab autosaves the draft the reply gave it" do
    reveal(stage: 1, answer: "Tab A's stage 1 answer.")
    autosave("Tab A's stage 2 draft", stage: "2")
    reveal(stage: 1, answer: "Tab B's stage 1 answer.")
    autosave(body["draft"], stage: body["stage"].to_s)

    expect(response).to have_http_status(:ok)
    expect(stored.answers["debugging"]).to eq("Tab A's stage 2 draft")
  end

  it "describes the stage this request froze, whatever another tab freezes after the lock is released" do
    raced = false
    allow_any_instance_of(DailyResponse).to receive(:freeze_debugging_stage!).and_wrap_original do |original, *args, **kwargs|
      original.call(*args, **kwargs).tap do
        next if raced

        raced = true
        DailyResponse.find(original.receiver.id).freeze_debugging_stage!("debugging", stage: 2, answer: "another tab", shown_scope: exercise.draft_scope)
      end
    end

    reveal(stage: 1)

    expect(response).to have_http_status(:ok)
    expect(body).to include("stage" => 2, "final" => false)
    expect(body["stage_html"]).to include("Stage 2 of 3")
    expect(body["frozen_html"]).not_to include("another tab")
  end

  it "refuses with a 409 when the response is deleted between the scope check and the lock" do
    allow_any_instance_of(DailyResponse).to receive(:freeze_debugging_stage!).and_wrap_original do |original, *args, **kwargs|
      DailyResponse.where(id: original.receiver.id).delete_all
      original.call(*args, **kwargs)
    end

    reveal(stage: 1)

    expect(response).to have_http_status(:conflict)
    expect(body["status"]).to eq("stale")
  end

  it "refuses a stage or answers that are not plain values with a 422 and freezes nothing" do
    [ { stage: { a: 1 }, answers: { debugging: "text" } }, { stage: 1, answers: "x" }, { stage: 1, answers: { debugging: { a: 1 } } },
      { stage: "one", answers: { debugging: "text" } } ].each do |posted|
      post debugging_stage_responses_path, params: { section: "debugging", draft_scope: exercise.draft_scope, **posted }, as: :json

      expect(response).to have_http_status(:unprocessable_content), posted.inspect
    end
    expect(stored&.frozen_debugging_stage_count("debugging").to_i).to eq(0)
  end

  it "refuses a stage that is not the open one as stale" do
    reveal(stage: 2)

    expect(response).to have_http_status(:conflict)
    expect(body["status"]).to eq("stale")
    expect(stored.frozen_debugging_stage_count("debugging")).to eq(0)
  end

  it "refuses a blank answer" do
    reveal(stage: 1, answer: "   ")

    expect(response).to have_http_status(:unprocessable_content)
    expect(stored.frozen_debugging_stage_count("debugging")).to eq(0)
  end

  it "refuses to freeze the last stage, which only submitting freezes" do
    reveal(stage: 1)
    reveal(stage: 2, answer: "b")
    reveal(stage: 3, answer: "c")

    expect(response).to have_http_status(:unprocessable_content)
    expect(stored.frozen_debugging_stage_count("debugging")).to eq(2)
  end

  it "refuses a page showing another set" do
    reveal(stage: 1, scope: "other")

    expect(response).to have_http_status(:conflict)
  end

  it "refuses a section that is not in the set" do
    post debugging_stage_responses_path, params: { section: "pattern", stage: 1, draft_scope: exercise.draft_scope }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "refuses a section in the set that has no later stage" do
    post debugging_stage_responses_path, params: { section: "code_review", stage: 1, draft_scope: exercise.draft_scope,
                                                   answers: { code_review: "An N+1." } }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(body["error"]).to eq(I18n.t("errors.responses.debugging_stage.not_staged"))
  end

  it "refuses once the set is submitted" do
    reveal(stage: 1)
    autosave("stage two", stage: 2, submit: "1")
    expect(stored).to be_submitted
    reveal(stage: 2, answer: "late")

    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "autosave after a stage froze" do
    before { reveal(stage: 1) }

    it "refuses a stale tab still showing the earlier stage with a 409 and writes nothing" do
      autosave("old tab text")

      expect(response).to have_http_status(:conflict)
      expect(stored.answers["debugging"]).to eq("")
    end

    it "saves a draft posted for the open stage" do
      autosave("stage two thoughts", stage: 2)

      expect(response).to have_http_status(:ok)
      expect(stored.answers["debugging"]).to eq("stage two thoughts")
    end

    it "changes the draft token, so an offline copy from before the freeze is not restored" do
      before_token = DailyResponse.new(answers: { "debugging" => "" }, section_ratings: {}, daily_exercise: exercise).draft_token

      expect(stored.draft_token).not_to eq(before_token)
    end
  end

  it "freezes the open stage on submit, so the frozen stages are every stage reached" do
    reveal(stage: 1)
    autosave("The retry charged again.", stage: 2)
    post responses_path, params: { response: { answers: { "debugging" => "The retry charged again." }, stages: { "debugging" => 2 },
                                               section_ratings: { "debugging" => "right_level" }, submit: "1",
                                               draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision } }, as: :json

    expect(response).to have_http_status(:ok)
    expect(stored).to be_submitted
    expect(stored.frozen_debugging_stages("debugging").map { |stage| stage["answer"] })
      .to eq([ "It could be a retry or a double click. I'd check the job log first.", "The retry charged again." ])
    expect(stored.answers["debugging"]).to eq("")
    expect(stored.answer_for("debugging")).to include("Stage 1:", "Stage 2: The retry charged again.")
    expect(stored.section_ratings).to eq("debugging" => "right_level")
  end

  it "refuses Start over once a stage is frozen, and keeps the stages" do
    reveal(stage: 1)
    delete start_over_response_path(stored)

    expect(response).to redirect_to(root_path)
    expect(flash[:alert]).to match(/locked in a debugging stage/)
    expect(stored.frozen_debugging_stage_count("debugging")).to eq(1)
  end

  it "still allows Regenerate once a stage is frozen" do
    reveal(stage: 1)

    expect(stored.replace_blocker).to be_nil
  end

  describe "a Guided case" do
    let(:case_data) { FakeService::Debugging::GUIDED.deep_dup.merge("pitched_at" => "junior", "support_mode" => "guided") }
    let(:sub_prompts) { I18n.t("sections.debugging.guided.sub_prompts") }

    it "shows stage 1's hint and its questions in the answer field, and no later hint" do
      get root_path

      expect(response.body).to include(CGI.escapeHTML(case_data["hint"]), I18n.t("sections.debugging.guided.hint_heading"))
      expect(response.body).to include(*sub_prompts[:first].map { |label| CGI.escapeHTML(label) })
      expect(response.body).not_to include(*case_data["answer_key"]["stages"].map { |stage| CGI.escapeHTML(stage["hint"]) })
    end

    it "answers a reveal with the next stage's hint and its questions as the draft" do
      reveal(stage: 1)

      expect(body["draft"]).to eq("#{sub_prompts[:middle].join("\n\n\n")}\n")
      expect(body["stage_html"]).to include(CGI.escapeHTML(case_data["answer_key"]["stages"][0]["hint"]))
      expect(body["stage_html"]).not_to include(CGI.escapeHTML(case_data["answer_key"]["stages"][1]["hint"]))
      reveal(stage: 2, answer: "What the new evidence rules in or out:\nOne enqueue.")

      expect(body["draft"]).to eq("#{sub_prompts[:last].join("\n\n\n")}\n")
    end

    it "refuses to lock in the untouched questions" do
      reveal(stage: 1, answer: "#{sub_prompts[:first].join("\n\n\n")}\n")

      expect(response).to have_http_status(:unprocessable_content)
      expect(stored.frozen_debugging_stage_count("debugging")).to eq(0)
    end
  end
end
