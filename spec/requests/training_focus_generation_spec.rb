require "rails_helper"

RSpec.describe "Training focus in ordinary practice", type: :request do
  let(:learner) { create_fake_provider_user }
  let(:other_learner) { create_fake_provider_user }

  def reviewed_work(date)
    exercise = learner.daily_exercises.create!(date: date, generated_at: date.noon,
      problem_set: { "code_review" => { "question" => "Which call loads the records?" } })
    learner.daily_responses.create!(date: date, daily_exercise: exercise, submitted_at: date.noon,
      answers: { "code_review" => "to_a loads the records." },
      ai_review: { "code_review" => { "rating" => "solid", "correct" => [ "Identified the call." ] } })
  end

  def choose_focus(topic)
    get setup_path
    form = Nokogiri::HTML(response.body).at_css("form[action='/setup/training_focus']")
    expect(form).to be_present
    baseline = form.at_css("input[name='training_focus[baseline]']")["value"]
    patch "/setup/training_focus", params: { training_focus: { topic: topic, baseline: baseline } }
    expect(response).to have_http_status(:redirect)
  end

  def generate_for(owner)
    calls = []
    allow_any_instance_of(FakeService).to receive(:call).and_wrap_original do |transport, request|
      calls << request.prompt if request.purpose == "generate_exercise"
      transport.call(request)
    end
    GenerateDailyExercisesJob.perform_now(user_id: owner.id)
    expect(owner.daily_exercises.exists?(date: Date.current)).to be(true), owner.reload.last_generation_error
    expect(calls).not_to be_empty
    calls.first.scan(/^- Optional scenario theme: (\w+)\./).flatten
  end

  it "uses the choosing learner's current theme for new drafts and preserves their submitted work" do
    monday = Date.new(2026, 10, 12)
    travel_to(monday.noon) do
      original = reviewed_work(monday - 3)
      assessment = original.attributes
      artifact = original.daily_exercise.attributes
      login_as(learner)

      choose_focus("performance")
      expect(generate_for(learner)).to eq(%w[performance])
      expect(generate_for(other_learner)).to be_empty

      choose_focus("reliability")
      travel 1.day
      expect(generate_for(learner)).to eq(%w[reliability])
      choose_focus("")
      travel 1.day
      expect(generate_for(learner)).to be_empty

      expect(original.reload.attributes).to eq(assessment)
      expect(original.daily_exercise.reload.attributes).to eq(artifact)
    end
  end
end
