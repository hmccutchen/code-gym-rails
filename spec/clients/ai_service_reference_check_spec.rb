require "rails_helper"

RSpec.describe AiService, "private reference checks" do
  let(:user) { User.create!(email: "reference-check@example.com") }
  let(:kind) { ExerciseSection::SystemDesign }
  let(:section) { FakeService::SystemDesign::INDEPENDENT }
  let(:service) { FakeService.new("fake-key") }

  def check(deadline = GenerationDeadline::NONE)
    service.send(:judged_generation_provider, deadline).check_reference.call(user, kind, section)
  end

  it "sends the private prompt and schema once through the ordinary judge route with a separate usage row" do
    prompt = ReferenceCheckPrompt.generate(kind: kind, section: section)
    expect(purpose_for(prompt.fetch(:system))).to eq("judge_section")
    expect(service).to receive(:call).once.and_wrap_original do |original, request|
      expect(request).to have_attributes(**prompt, purpose: "judge_section", sensitive?: true, history: [],
        max_tokens: CallProfiles::JUDGE_MAX_TOKENS, single_attempt: true, worst_case_seconds: CallProfiles::REFERENCE_CHECK_SECONDS)
      original.call(request)
    end

    expect(check).to be(true)
    expect(user.api_usages.sole).to have_attributes(purpose: "judge_section", provider: "fake", requested_model: "fake")
  end

  it "returns false only for an explicit rejection" do
    allow(service).to receive(:call).and_return(text: '{"status":"reject"}')
    expect(check).to be(false)
  end

  it "refuses malformed or ambiguous answers without exposing their contents" do
    logs = []
    %i[warn error].each { |level| allow(Rails.logger).to receive(level) { |line| logs << line } }
    [ nil, "PRIVATE", '["PRIVATE"]', '{"status":"PRIVATE"}', '{"status":"keep","reason":"PRIVATE"}',
      '{"status":"reject","status":"keep"}', '{"status":"edit"}' ].each do |text|
      allow(service).to receive(:call).and_return(text: text)
      expect { check }.to raise_error(JudgeVerdict::Invalid) do |error|
        expect(error.message).not_to include("PRIVATE")
        expect(error.cause).to be_nil
      end
    end
    expect(logs.join).not_to include("PRIVATE")
  end

  it "honors the operation deadline before dispatch or usage" do
    expect(service).not_to receive(:call)
    deadline = GenerationDeadline.new((CallProfiles::REFERENCE_CHECK_SECONDS - 1).seconds.from_now)
    expect { check(deadline) }.to raise_error(ProviderError::DeadlineError)
    expect(user.api_usages).to be_empty
  end
end
