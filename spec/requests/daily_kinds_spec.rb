require "rails_helper"

RSpec.describe "Swapping a daily section kind", type: :request do
  let(:json) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:user) { create_fake_provider_user }

  before { login_as(user) }

  def swap(place, kind, version: user.reload.section_kind_preferences_version, exercise: user.daily_exercises.order(:date).last,
           draft_scope: exercise&.draft_scope)
    patch daily_kind_path(place), params: { kind: kind, exercise_id: exercise&.id, draft_scope: draft_scope,
                                            section_kind_preferences_version: version }.to_json, headers: json
  end

  def body = JSON.parse(response.body)

  it "saves the pair and answers with the reply, the new pair and the new version" do
    swap(1, "architecture")

    expect(response).to have_http_status(:ok)
    expect(body).to eq(
      "status" => "saved", "message" => "Saved. This starts with your next set.", "want_it_today" => nil,
      "want_it_today_link" => nil, "panels" => {}, "set_changed" => I18n.t("daily_kinds.picker.set_changed"),
      "daily_kinds" => %w[code_review architecture], "section_kind_preferences_version" => user.reload.section_kind_preferences_version
    )
    expect(user.daily_kind_swap_events.sole).to have_attributes(from_kind: "design_comparison", to_kind: "architecture")
  end

  it "preserves the paused saved reply and nullable offer fields" do
    user.update!(paused_generation_at: Time.current)

    swap(1, "architecture")

    expect(response).to have_http_status(:ok)
    expect(body).to eq(
      "status" => "saved",
      "message" => "Saved. This starts with your next set. Generation is paused, so that's the next set you generate or the first one after you resume.",
      "want_it_today" => nil, "want_it_today_link" => nil, "panels" => {},
      "set_changed" => I18n.t("daily_kinds.picker.set_changed"), "daily_kinds" => %w[code_review architecture],
      "section_kind_preferences_version" => user.reload.section_kind_preferences_version
    )
  end

  it "preserves the captured reply when pause and regeneration state change after the swap" do
    exercise = DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
      plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    allow(DailyKindSwap).to receive(:call).and_wrap_original do |original, owner, **attributes|
      outcome = original.call(owner, **attributes)
      owner.update!(paused_generation_at: Time.current)
      exercise.update!(regenerated_at: Time.current)
      outcome
    end

    swap(1, "architecture", exercise: exercise)

    expect(response).to have_http_status(:ok)
    expect(body).to include(
      "message" => "Saved. This starts with your next set.",
      "want_it_today" => "Want it in today's set? Generate a new set. This replaces every answer you've typed so far.",
      "want_it_today_link" => "Go to Generate new set"
    )
    expect(user.reload.paused_generation_at).to be_present
    expect(exercise.reload.regenerated_at).to be_present
    expect(user.daily_kind_swap_events.count).to eq(1)
  end

  it "renders a fresh panel for every daily card on today's set, each carrying the new version" do
    exercise = DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                                     problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                                     plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    swap(1, "architecture")

    version = user.reload.section_kind_preferences_version
    expect(body["panels"].keys).to eq(%w[0 1])
    expect(body["panels"].values).to all(include(%(data-version="#{version}")))
    expect(body["panels"]["1"]).to include(%(aria-label="Swap Design Comparison for another kind"))
      .and include("#{I18n.t("sections.architecture.name")} is now one of your regular preferences.")
      .and include(%(id="daily-kind-1-design_comparison"))
    expect(body["panels"]["0"]).to include(%(<span class="daily-kind-badge" id="daily-kind-0-architecture-badge-0">Already regular</span>))
    expect(exercise.reload.problem_set.keys).to eq(%w[code_review design_comparison])
  end

  it "renders each panel as a sheet with the server's badges, guide lines and primary labels" do
    DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                          problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                          plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    swap(1, "plan_review")

    sheet = Nokogiri::HTML.fragment(body["panels"]["0"]).at_css("dialog#daily-kind-0-sheet.daily-kind-sheet")
    expect(sheet["aria-labelledby"]).to eq("daily-kind-0-title")
    expect(sheet.at_css("#daily-kind-0-title").text).to eq(I18n.t("daily_kinds.picker.title"))
    expect(sheet.at_css("label[data-kind='code_review'] .daily-kind-badge.daily-kind-badge-now").text).to eq("Now")
    expect(sheet.at_css("label[data-kind='plan_review'] .daily-kind-badge:not(.daily-kind-badge-now)").text).to eq("Already regular")
    expect(sheet.at_css("#daily-kind-0-plan_review")["disabled"]).not_to be_nil
    expect(sheet.at_css("#daily-kind-0-ambiguity_hunt")["disabled"]).to be_nil
    expect(sheet.at_css("#daily-kind-0-challenge-short").text).to eq(SectionKindGuide.for("challenge")[:short])
    expect(sheet.at_css("#daily-kind-0-challenge")["data-confirm-label"]).to eq("Swap to Coding Challenge")
    expect(sheet.at_css("#daily-kind-0-ambiguity_hunt")["data-confirm-label"]).to eq("Swap to Ambiguity Hunt")
    expect(sheet.at_css("#daily-kind-0-plan_review")["data-confirm-label"]).to be_nil
    expect(sheet.at_css(".daily-kind-sheet-footer #daily-kind-0-challenge-consequences")).to be_present
  end

  it "renders the panels for the set the page shows, so a dashboard left open past midnight still refreshes" do
    yesterday = DailyExercise.create!(user: user, date: Date.current - 1, language: "ruby_rails", generated_at: 1.day.ago,
                                      problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                                      plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    swap(1, "architecture", exercise: yesterday)

    expect(body["panels"].keys).to eq(%w[0 1])

    swap(1, "pattern", version: 0, exercise: yesterday)
    expect(response).to have_http_status(:conflict)
    expect(body["panels"].keys).to eq(%w[0 1])
  end

  it "renders no panels for a set another tab regenerated, and says the cards are out of date" do
    exercise = DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: 1.hour.ago,
                                     problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                                     plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    shown = exercise.draft_scope
    user.update!(daily_section_kinds: %w[architecture design_comparison])
    exercise.update!(generated_at: Time.current, regenerated_at: Time.current,
                     problem_set: { "architecture" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                     plan_notes: { "daily_kinds" => %w[architecture design_comparison], "size" => 2 })

    swap(1, "pattern", exercise: exercise, draft_scope: shown)
    expect(response).to have_http_status(:ok)
    expect(body).to include("panels" => {}, "set_changed" => I18n.t("daily_kinds.picker.set_changed"))

    swap(1, "challenge", version: 0, exercise: exercise, draft_scope: shown)
    expect(response).to have_http_status(:conflict)
    expect(body).to include("panels" => {}, "set_changed" => I18n.t("daily_kinds.picker.set_changed"))

    swap(1, "challenge", exercise: exercise)
    expect(body["panels"].keys).to eq(%w[0 1])
    expect(body["set_changed"]).to be_nil
  end

  it "renders no panels for another user's set" do
    other = User.create!(email: "other@example.com")
    theirs = DailyExercise.create!(user: other, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                                   problem_set: { "code_review" => { "question" => "q" } },
                                   plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    swap(1, "architecture", exercise: theirs)

    expect(body["panels"]).to eq({})
  end

  it "names the button the want-it-today line points at only when that line is offered" do
    DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                          problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                          plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    swap(1, "architecture")

    expect(body).to include("want_it_today" => I18n.t("daily_kinds.swap.want_it_today"),
                            "want_it_today_link" => I18n.t("daily_kinds.picker.generate_link"))
  end

  it "keeps both offer fields null once the shown set has been submitted" do
    exercise = DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "code_review" => { "question" => "q" } },
      plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    exercise.create_daily_response!(user: user, date: exercise.date, submitted_at: Time.current,
      answers: { "code_review" => "An answer already submitted." })

    swap(1, "architecture", exercise: exercise)

    expect(response).to have_http_status(:ok)
    expect(body).to include("want_it_today" => nil, "want_it_today_link" => nil)
  end

  [ [ 2, "architecture", "invalid_place", "That daily section doesn't exist." ],
    [ 1, "retired_kind", "unknown_kind", "That section kind doesn't exist." ],
    [ 0, "code_review", "unchanged", "That kind is already in this daily section." ] ].each do |place, kind, reason, message|
    it "preserves the #{reason} refusal reply" do
      swap(place, kind)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to eq("status" => reason, "error" => message, "daily_kinds" => %w[code_review design_comparison],
        "section_kind_preferences_version" => user.reload.section_kind_preferences_version)
      expect(user.daily_kind_swap_events).to be_empty
    end
  end

  it "refuses a pair the rules do not allow with a 422 naming the reason" do
    swap(0, "design_comparison")

    expect(response).to have_http_status(:unprocessable_content)
    expect(body).to eq("status" => "already_daily", "error" => "That kind is already a daily section.",
      "daily_kinds" => %w[code_review design_comparison],
      "section_kind_preferences_version" => user.reload.section_kind_preferences_version)
    expect(user.daily_kind_swap_events).to be_empty
  end

  it "answers an unexpected validation failure with a 422, not a server error" do
    user.update_columns(daily_section_count: 9)

    swap(1, "architecture")

    expect(response).to have_http_status(:unprocessable_content)
    expect(body).to eq("status" => "invalid", "error" => "That swap couldn't be saved. Reload the page and try again.",
      "daily_kinds" => %w[code_review design_comparison],
      "section_kind_preferences_version" => user.reload.section_kind_preferences_version)
  end

  it "refuses a page behind the stored version with a 409 carrying the current pair" do
    stale = user.section_kind_preferences_version
    user.update!(daily_section_kinds: %w[pattern design_comparison])

    swap(1, "architecture", version: stale)

    expect(response).to have_http_status(:conflict)
    expect(body).to eq("status" => "stale", "error" => "Your daily sections changed in another tab. Reload the page to see them.",
      "daily_kinds" => %w[pattern design_comparison], "panels" => {},
      "set_changed" => I18n.t("daily_kinds.picker.set_changed"),
      "section_kind_preferences_version" => user.reload.section_kind_preferences_version)
    expect(user.daily_section_kinds).to eq(%w[pattern design_comparison])
  end

  it "sends a stale page fresh panels for the stored pair and version, and a 422 none" do
    DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                          problem_set: { "code_review" => { "question" => "q" }, "design_comparison" => { "question" => "q" } },
                          plan_notes: { "daily_kinds" => %w[code_review design_comparison], "size" => 2 })
    stale = user.section_kind_preferences_version
    user.update!(daily_section_kinds: %w[pattern design_comparison])

    swap(1, "architecture", version: stale)

    expect(body["panels"].keys).to eq(%w[0 1])
    expect(body["panels"]["0"]).to include(%(data-version="#{user.reload.section_kind_preferences_version}"))
      .and include("Swap Code Review").and include("#{I18n.t("sections.pattern.name")} is now one of your regular preferences.")

    swap(1, "design_comparison")
    expect(response).to have_http_status(:unprocessable_content)
    expect(body).not_to have_key("panels")
  end

  it "keeps a weight on a kind through swap, Exercise mix edit and swap back" do
    user.update!(section_kind_weights: { "challenge" => 2.0 })

    swap(1, "challenge")
    patch profile_path, params: { user: { section_kind_weights: { "architecture" => 0.5 }, excluded_section_kinds: [],
                                          section_kind_preferences_version: user.reload.section_kind_preferences_version } },
                        as: :json
    expect(response).to have_http_status(:ok)
    swap(1, "design_comparison")

    expect(user.reload.section_kind_weights).to eq("challenge" => 2.0, "architecture" => 0.5)
    expect(user.daily_section_kinds).to eq([])
  end
end
