require "rails_helper"

RSpec.describe "Requests from a running account's set left open past midnight", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create_user_with_key(email: "late@example.com").tap { |owner| owner.update!(learner_notes_enabled: true) } }
  let(:after_midnight) { Time.utc(2026, 11, 18, 2) }
  let(:yesterday) { Date.new(2026, 11, 17) }
  let(:problem_set) do
    { "code_review" => { "question" => "Find the bug", "snippet" => "def a; end", "concept" => "n_plus_one" },
      "pseudocode_to_code" => FakeService::EXERCISE_PROBLEM_SET["pseudocode_to_code"] }
  end
  let!(:open_set) { set_on(yesterday) }
  let!(:shown_scope) { open_set.draft_scope }

  around { |example| travel_to(after_midnight) { example.run } }

  before do
    stub_env("LEARNER_NOTES" => "1", "HELD_SET_LOOKUP" => nil)
    allow_any_instance_of(AiService).to receive(:duck_response).and_return("What runs first?")
    allow_any_instance_of(AiService).to receive(:critique_pseudocode).and_return(gaps_found: false, gaps: [])
    login_as(user)
  end

  def set_on(date)
    DailyExercise.create!(user: user, date: date, generated_at: Time.current, language: "ruby_rails", problem_set: problem_set)
  end

  def body = response.parsed_body

  def save(scope = shown_scope, submit: false)
    post responses_path, params: { response: { draft_scope: scope, manifest_revision: open_set.manifest_revision,
                                               answers: { code_review: "It loads per row." },
                                               section_ratings: { code_review: "right_level" }, submit: submit ? "1" : nil }.compact }, as: :json
  end

  OPEN_SET_CALLERS = {
    "an autosave" => ->(scope) { save(scope) },
    "a duck send" => ->(scope) { post duck_thread_responses_path, params: { section: "code_review", message: "hi", version: 0, draft_scope: scope }, as: :json },
    "a duck Clear" => ->(scope) { delete duck_thread_responses_path, params: { section: "code_review", draft_scope: scope }, as: :json },
    "the pseudocode critique" => ->(scope) { post pseudocode_critique_responses_path, params: { section: "pseudocode_to_code", pseudocode: "sort then walk", draft_scope: scope }, as: :json }
  }.freeze

  OPEN_SET_CALLERS.each do |name, send_request|
    describe name do
      it "works on the open set and leaves it on its own date" do
        instance_exec(shown_scope, &send_request)

        expect(response).to have_http_status(:ok)
        expect(open_set.reload.date).to eq(yesterday)
        expect(DailyResponse.where(daily_exercise: open_set).pluck(:date)).to all(eq(yesterday))
      end

      it "refuses as stale once a newer set exists" do
        set_on(Date.current)

        instance_exec(shown_scope, &send_request)

        expect(response).to have_http_status(:conflict)
        expect(open_set.daily_response).to be_nil
      end
    end
  end

  it "keeps the draft on the open set's response, not a new one" do
    open_set.create_daily_response!(user: user, date: yesterday, answers: { "code_review" => "draft" })

    save

    expect(user.daily_responses.sole.answers).to eq("code_review" => "It loads per row.")
  end

  describe "a late submission" do
    it "counts for the day the set was dated" do
      save(submit: true)

      expect(body).to include("submitted" => true)
      expect(open_set.daily_response.reload.date).to eq(yesterday)
      expect(user.current_streak).to eq(1)
    end

    it "keeps the set shown with its review until the hand-out, with no generation started" do
      save(submit: true)

      get root_path

      expect(response.body).to include(open_set.draft_scope)
      expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("GenerateDailyExercisesJob")
    end

    it "lets the explanation box answer for the submitted set" do
      save(submit: true)

      get reply_status_learner_explanation_path, params: { note_id: "1", explanation_stamp: "x", draft_scope: shown_scope }, as: :json

      expect(body["error"]).to eq(I18n.t("learner_notes.reply.no_explanation"))
    end
  end

  it "answers the readiness check for the open set" do
    post readiness_responses_path, params: { response: { draft_scope: shown_scope, manifest_revision: open_set.manifest_revision,
                                                         answers: { code_review: "" }, section_ratings: { code_review: nil } } }, as: :json

    expect(response).to have_http_status(:ok)
    expect(body).to include("submitted" => false)
  end

  it "finds the open set for the explanation box, which refuses before submission" do
    post learner_explanation_path, params: { section: "code_review", explanation: "One per row.", draft_scope: shown_scope }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(body["error"]).to eq(I18n.t("learner_notes.explain.before_submit"))
  end

  describe "the dashboard" do
    it "shows the open set and starts no generation before the hand-out" do
      get root_path

      expect(response.body).to include(shown_scope)
      expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("GenerateDailyExercisesJob")
      expect(open_set.reload.date).to eq(yesterday)
    end

    it "starts today's generation once the hand-out is due" do
      travel((ScheduledGeneration::START_HOUR - after_midnight.hour).hours)
      get root_path

      expect(enqueued_jobs.map { |job| job["job_class"] }).to include("GenerateDailyExercisesJob")
    end

    it "keeps showing the open set after the hand-out when today's generation failed" do
      travel((ScheduledGeneration::START_HOUR - after_midnight.hour).hours)
      user.update!(last_generation_error_date: Date.current, last_generation_error: "Couldn't generate a new set.")

      get root_path

      expect(response.body).to include(shown_scope)
      expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("GenerateDailyExercisesJob")
    end

    it "offers a retry beside the open set when today's generation failed" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "Couldn't generate a new set.")

      get root_path

      form = Nokogiri::HTML(response.body).at_css("form[action='#{generate_path}']")
      expect(form).to be_present
      expect(form.text).to include(I18n.t("dashboard.generation_failed.try_again"))
      expect(response.body).to include(ERB::Util.html_escape(I18n.t("dashboard.exercise.overrun_generation_failed", error: "")))
    end

    it "shows the generating page after Try again, whatever the hour" do
      user.update!(last_generation_error_date: Date.current, last_generation_error: "Couldn't generate a new set.")

      post generate_path
      expect { follow_redirect! }.not_to have_enqueued_job(GenerateDailyExercisesJob)

      expect(Nokogiri::HTML(response.body).at_css("[data-controller~='generating']")).to be_present
    end

    it "offers no retry beside the open set when nothing failed" do
      get root_path

      expect(Nokogiri::HTML(response.body).at_css("form[action='#{generate_path}']")).to be_nil
    end

    it "keeps showing the open set over a weekend, when nothing would generate" do
      travel_to(Time.utc(2026, 11, 21, ScheduledGeneration::START_HOUR + 2))
      login_as(user)

      get root_path

      expect(response.body).to include(shown_scope)
      expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("GenerateDailyExercisesJob")
    end

    it "sends an account with no key to the key screen instead of the open set" do
      user.remove_api_key("anthropic")
      user.save!

      get root_path

      expect(response).to redirect_to(setup_path)
    end

    it "dates the header with the open set's own day" do
      get root_path

      header = Nokogiri::HTML(response.body).at_css(".page-header .date").text
      expect(header).to include(I18n.l(yesterday, format: :weekday))
      expect(header).not_to include(I18n.l(Date.current, format: :weekday))
    end

    it "answers freshness as current for the open set's scope" do
      stub_env("STALE_SET_BANNER" => "1")

      get dashboard_freshness_path, params: { shown: shown_scope }, as: :json

      expect(body).to eq("stale" => false, "replaced" => false)
    end

    it "answers freshness as stale once a newer set exists" do
      set_on(Date.current)

      get dashboard_freshness_path, params: { shown: shown_scope }, as: :json

      expect(body).to include("stale" => true)
    end
  end

  describe "Start over" do
    it "clears the open set's answers in place of the not-today refusal" do
      save
      response_id = user.daily_responses.sole.id

      delete start_over_response_path(response_id)

      expect(flash[:notice]).to eq(I18n.t("flash.responses.answers_cleared"))
      expect(DailyResponse.where(id: response_id)).to be_empty
    end

    it "refuses once a newer set exists" do
      save
      response_id = user.daily_responses.sole.id
      set_on(Date.current)

      delete start_over_response_path(response_id)

      expect(flash[:alert]).to eq(I18n.t("flash.responses.start_over_not_current"))
      expect(DailyResponse.where(id: response_id)).to exist
    end
  end

  describe "pausing while the open set is current" do
    def pause = patch toggle_generation_account_path, params: { paused: "1" }
    def resume = patch toggle_generation_account_path, params: { paused: "0" }

    it "holds the open set and its draft, and shows it after a resume days later" do
      save
      pause

      travel 2.days
      login_as(user)
      resume
      get root_path

      expect(open_set.reload.date).to eq(Date.current)
      expect(response.body).to include(open_set.draft_scope)
      expect(user.daily_responses.sole.answers).to eq("code_review" => "It loads per row.")
    end

    it "holds Friday's set when the pause comes after midnight on Monday" do
      friday_set = set_on(Date.new(2026, 11, 20))
      travel_to(Time.utc(2026, 11, 23, 1))
      login_as(user)
      pause

      travel 1.day
      login_as(user)
      resume
      get root_path

      expect(friday_set.reload.date).to eq(Date.new(2026, 11, 24))
      expect(response.body).to include(friday_set.draft_scope)
      expect(open_set.reload.date).to eq(yesterday)
    end
  end
end
