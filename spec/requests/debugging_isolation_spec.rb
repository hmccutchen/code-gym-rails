require "rails_helper"

RSpec.describe "What a Debugging section shows before each stage", type: :request do
  let(:user) { create_fake_provider_user }
  let(:case_data) { FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level") }
  let(:key) { case_data["answer_key"] }
  let(:stage_two) { key["stages"][0]["evidence"] }
  let(:stage_three) { key["stages"][1]["evidence"] }
  let(:private_text) { [ *key["causes"], *key["causal_chain"], *key["alternatives"], *key["discriminating_observations"] ] }

  let!(:exercise) do
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                          section_order: %w[debugging], problem_set: { "debugging" => case_data })
  end

  before { login_as(user) }

  def reveal(stage)
    post debugging_stage_responses_path,
         params: { section: "debugging", stage: stage, draft_scope: exercise.draft_scope, answers: { debugging: "My answer #{stage}" } }, as: :json
  end

  def provider_context(message)
    captured = nil
    allow_any_instance_of(FakeService).to receive(:call_and_read) { |_service, _user, request| captured = request }
    AiService.for(user).duck_response(user, exercise.reload, section: "debugging", message: message)
    "#{captured.system}\n#{captured.prompt}"
  end

  describe "the page" do
    it "shows the symptom and stage 1, and no later evidence or key, before any stage is frozen" do
      get root_path

      expect(response.body).to include(CGI.escapeHTML(case_data["symptom"]), "Stage 1 of 3")
      expect(response.body).not_to include(CGI.escapeHTML(stage_two), CGI.escapeHTML(stage_three))
      private_text.each { |text| expect(response.body).not_to include(CGI.escapeHTML(text)) }
    end

    it "shows stage 2 once stage 1 is frozen, and still not stage 3" do
      reveal(1)
      get root_path

      expect(response.body).to include(CGI.escapeHTML(stage_two), "My answer 1")
      expect(response.body).not_to include(CGI.escapeHTML(stage_three))
      private_text.each { |text| expect(response.body).not_to include(CGI.escapeHTML(text)) }
    end

    it "keeps the concept hidden before submission, since it names the cause" do
      get root_path

      expect(response.body).not_to include(case_data["concept"].humanize)
    end
  end

  describe "the duck and the explanation" do
    it "hands the duck only the symptom and stage 1 before any stage is frozen" do
      context = provider_context("Where do I start?")

      expect(context).to include(case_data["symptom"])
      expect(context).not_to include(stage_two, stage_three)
      private_text.each { |text| expect(context).not_to include(text) }
    end

    it "hands the duck each stage only once it is revealed" do
      reveal(1)
      context = provider_context("Where do I start?")

      expect(context).to include(stage_two)
      expect(context).not_to include(stage_three)
    end

    it "keeps the hidden stages out of the explanation request too" do
      context = provider_context(DuckPrompt::EXPLAIN_REQUEST)

      expect(context).not_to include(stage_two, stage_three)
      private_text.each { |text| expect(context).not_to include(text) }
    end
  end

  describe "logs and diagnostics" do
    it "filters the frozen answer out of the request log and the stored stages out of inspect" do
      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
      filtered = filter.filter("section" => "debugging", "stage" => "1", "answers" => { "debugging" => "secret answer" })
      reveal(1)

      expect(filtered.to_s).not_to include("secret answer")
      expect(user.daily_responses.sole.inspect).not_to include("My answer 1")
    end

    it "strips the whole case key wherever a section is stripped of answer keys" do
      stripped = ExerciseSection.section_without_answer_keys(case_data).to_json

      expect(stripped).not_to include(stage_two)
      private_text.each { |text| expect(stripped).not_to include(text) }
    end

    it "parses the Debugging judge's reply without logging it raw, since the judge saw the key" do
      service = AiService.for(user)
      allow(service).to receive(:parse_json_object).and_call_original

      service.judge_section(user, ExerciseSection::Debugging, case_data, rung: "mid_level", locked: false)

      expect(service).to have_received(:parse_json_object).with(anything, subject: "debugging verdict", log_raw: false, reply: kind_of(Hash))
    end
  end

  describe "a Guided case's hints" do
    let(:case_data) { FakeService::Debugging::GUIDED.deep_dup.merge("pitched_at" => "junior", "support_mode" => "guided") }
    let(:stage_two_hint) { key["stages"][0]["hint"] }
    let(:stage_three_hint) { key["stages"][1]["hint"] }

    it "keeps each later hint off the page until its stage is revealed" do
      get root_path
      expect(response.body).to include(CGI.escapeHTML(case_data["hint"]))
      expect(response.body).not_to include(CGI.escapeHTML(stage_two_hint), CGI.escapeHTML(stage_three_hint))

      reveal(1)
      get root_path
      expect(response.body).to include(CGI.escapeHTML(stage_two_hint))
      expect(response.body).not_to include(CGI.escapeHTML(stage_three_hint))
    end

    it "keeps each later hint out of the duck and the explanation request until its stage is revealed" do
      [ "Where do I start?", DuckPrompt::EXPLAIN_REQUEST ].each do |message|
        context = provider_context(message)

        expect(context).to include(case_data["hint"])
        expect(context).not_to include(stage_two_hint, stage_three_hint)
      end

      reveal(1)
      expect(provider_context("Where do I start?")).to include(stage_two_hint)
      expect(provider_context("Where do I start?")).not_to include(stage_three_hint)
    end

    it "keeps the later hints under answer_key, so the log filter and every answer-key strip site remove them" do
      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
      shown = [ filter.filter(case_data).inspect, ExerciseSection.section_without_answer_keys(case_data).to_json,
                ExerciseSection::Debugging.visible(case_data, through: 1).inspect ]

      shown.each { |text| expect(text).not_to include(stage_two_hint, stage_three_hint) }
    end
  end
  describe "the finding judge" do
    it "sees the symptom and the first question, and no later stage or key" do
      captured = nil
      allow_any_instance_of(FakeService).to receive(:call_and_read) { |_service, _user, request| captured = request }
      AiService.for(user).judge_section(user, ExerciseSection::Debugging, case_data.merge("support_mode" => "independent"),
                                        rung: "mid_level", locked: false, prior_finding_artifact: "Order 12 shows two refunds.")
      sent = "#{captured.system}\n#{captured.prompt}"

      expect(sent).to include(case_data["symptom"].to_json[1..-2], case_data["question"])
      expect(sent).not_to include("answer_key", stage_two.to_json[1..-2], stage_three.to_json[1..-2])
      private_text.each { |text| expect(sent).not_to include(text.to_json[1..-2]) }
    end
  end
end
